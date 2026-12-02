defmodule Tiriko.Metering do
  @moduledoc """
  Meter readings: storing what the controllers send, manual fallback entries,
  and working out usage between two moments.

  Every reading is the meter's cumulative register in litres. Usage over a
  period is register(end) − register(start), where register(t) is the latest
  reading at or before t (or the meter's start reading if there is none yet).
  """
  import Ecto.Query
  alias Tiriko.{Repo, Audit}
  alias Tiriko.Metering.Reading
  alias Tiriko.Network.Meter

  def topic(meter_id), do: "meter:#{meter_id}"

  @doc """
  Stores a device reading. Returns `{:ok, meter, delta_l}` where `delta_l` is
  the litres since the meter's previous latest reading (0 for duplicates or
  late, out-of-order readings that were buffered while 4G was down).
  """
  def ingest(%Meter{} = meter, %DateTime{} = time, cumulative_l, flow_lpm \\ nil) do
    time = DateTime.truncate(time, :second)
    cumulative = to_decimal(cumulative_l)

    {inserted, _} =
      Repo.insert_all(
        Reading,
        [%{meter_id: meter.id, time: time, cumulative_l: cumulative,
           flow_lpm: flow_lpm && to_decimal(flow_lpm), source: "device"}],
        on_conflict: :nothing,
        conflict_target: [:meter_id, :time]
      )

    newer? = is_nil(meter.last_reading_at) or DateTime.compare(time, meter.last_reading_at) == :gt

    if inserted == 1 and newer? do
      previous = meter.last_reading_l || meter.start_reading_l
      delta = Decimal.sub(cumulative, previous)

      if Decimal.negative?(delta) do
        Tiriko.Alerts.raise_alert(:meter_tamper,
          meter: meter,
          message: "#{meter.name}: register went backwards (#{previous} → #{cumulative} L). Meter reset, swapped or tampered?"
        )
      end

      meter = update_latest(meter, time, cumulative)
      Phoenix.PubSub.broadcast(Tiriko.PubSub, topic(meter.id), {:reading, meter.id, time, cumulative})
      {:ok, meter, max_zero(delta)}
    else
      {:ok, meter, Decimal.new(0)}
    end
  end

  defp update_latest(meter, time, cumulative) do
    {1, [m]} =
      from(m in Meter, where: m.id == ^meter.id, select: m)
      |> Repo.update_all(set: [last_reading_l: cumulative, last_reading_at: time])

    %{m | station: meter.station}
  end

  @doc "Manual reading by owner/admin (meter offline or replaced). Photo required; logged."
  def create_manual_reading(actor, attrs) do
    attrs = Map.put(stringify(attrs), "entered_by_id", actor.id)

    with :ok <- authorize_manual(actor),
         {:ok, r} <- %Reading{} |> Reading.manual_changeset(attrs) |> Repo.insert() do
      meter = Repo.get!(Meter, r.meter_id)

      if is_nil(meter.last_reading_at) or DateTime.compare(r.time, meter.last_reading_at) == :gt do
        update_latest(meter, r.time, r.cumulative_l)
      end

      Audit.log(actor, "reading.manual", meter, %{time: r.time, cumulative_l: r.cumulative_l,
        photo: r.photo_path, note: r.note})

      {:ok, r}
    end
  end

  defp authorize_manual(%{role: role}) when role in ~w(owner admin), do: :ok
  defp authorize_manual(_), do: {:error, :forbidden}

  @doc "The meter register at time `t`."
  def register_at(meter_id, %DateTime{} = t) do
    from(r in Reading, where: r.meter_id == ^meter_id and r.time <= ^t,
      order_by: [desc: r.time], limit: 1, select: r.cumulative_l)
    |> Repo.one() ||
      Repo.one(from m in Meter, where: m.id == ^meter_id, select: m.start_reading_l)
  end

  @doc """
  Litres used by each meter between `from` and `to`. Returns %{meter_id => Decimal}.
  One query for any number of meters.
  """
  def usage(meter_ids, %DateTime{} = from, %DateTime{} = to) when is_list(meter_ids) do
    if meter_ids == [] do
      %{}
    else
      ids = Enum.map(meter_ids, &Ecto.UUID.dump!/1)

      %{rows: rows} =
        Repo.query!(
          """
          SELECT m.id,
            COALESCE((SELECT r.cumulative_l FROM readings r WHERE r.meter_id = m.id AND r.time <= $2
                      ORDER BY r.time DESC LIMIT 1), m.start_reading_l)
          - COALESCE((SELECT r.cumulative_l FROM readings r WHERE r.meter_id = m.id AND r.time <= $1
                      ORDER BY r.time DESC LIMIT 1), m.start_reading_l)
          FROM meters m WHERE m.id = ANY($3)
          """,
          [from, to, ids]
        )

      Map.new(rows, fn [id, used] -> {Ecto.UUID.load!(id), max_zero(used)} end)
    end
  end

  def total_usage(meter_ids, from, to) do
    meter_ids |> usage(from, to) |> Map.values() |> Enum.reduce(Decimal.new(0), &Decimal.add/2)
  end

  @doc """
  Usage per bucket for charts. `bucket` is "1 hour", "1 day", "1 week" or
  "1 month". Returns [%{at: DateTime, litres: Decimal}] in time order.
  """
  def series(meter_id, bucket, %DateTime{} = from, %DateTime{} = to)
      when bucket in ["1 hour", "1 day", "1 week", "1 month"] do
    %{rows: rows} =
      Repo.query!(
        """
        SELECT time_bucket($1::text::interval, time AT TIME ZONE 'UTC', 'Africa/Nairobi') AS b, last(cumulative_l, time)
        FROM readings WHERE meter_id = $2 AND time > $3 AND time <= $4
        GROUP BY b ORDER BY b
        """,
        [bucket, Ecto.UUID.dump!(meter_id), from, to]
      )

    start = register_at(meter_id, from)

    {points, _} =
      Enum.map_reduce(rows, start, fn [b, last], prev ->
        {%{at: b, litres: max_zero(Decimal.sub(last, prev))}, last}
      end)

    points
  end

  def recent_readings(meter_id, limit \\ 50) do
    from(r in Reading, where: r.meter_id == ^meter_id, order_by: [desc: r.time], limit: ^limit,
      preload: :entered_by)
    |> Repo.all()
  end

  defp max_zero(%Decimal{} = d), do: if(Decimal.negative?(d), do: Decimal.new(0), else: d)
  defp to_decimal(%Decimal{} = d), do: d
  defp to_decimal(n) when is_integer(n), do: Decimal.new(n)
  defp to_decimal(n) when is_float(n), do: Decimal.from_float(n) |> Decimal.round(3)
  defp to_decimal(n) when is_binary(n), do: Decimal.new(n)

  defp stringify(attrs), do: Map.new(attrs, fn {k, v} -> {to_string(k), v} end)
end
