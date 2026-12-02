defmodule Tiriko.Network do
  @moduledoc "Stations, meters, sales points and building accounts."
  import Ecto.Query
  alias Tiriko.{Repo, Audit}
  alias Tiriko.Network.{Station, Meter, SalesPoint, BuildingAccount}

  @topic "network"
  def subscribe, do: Phoenix.PubSub.subscribe(Tiriko.PubSub, @topic)
  defp broadcast(msg), do: Phoenix.PubSub.broadcast(Tiriko.PubSub, @topic, msg)

  ## Stations

  def list_stations(opts \\ []) do
    q = from s in Station, order_by: [desc: s.kind == "main", asc: s.name]
    q = if Keyword.get(opts, :active_only, false), do: where(q, [s], s.active), else: q
    Repo.all(q)
  end

  def get_station!(id), do: Repo.get!(Station, id)
  def get_station_by_controller(controller_id), do: Repo.get_by(Station, controller_id: controller_id)

  def get_station_full!(id) do
    Station
    |> Repo.get!(id)
    |> Repo.preload([:inlet_meter, meters: from(m in Meter, where: m.active, order_by: m.name),
      sales_points: [:meter], building_accounts: [:meter]])
  end

  def main_station, do: Repo.one(from s in Station, where: s.kind == "main" and s.active, limit: 1)

  def change_station(%Station{} = s, attrs \\ %{}), do: Station.changeset(s, attrs)

  def create_station(actor, attrs) do
    with {:ok, s} <- %Station{} |> Station.changeset(attrs) |> Repo.insert() do
      Audit.log(actor, "station.create", s, Map.take(s, [:name, :code, :kind]))
      broadcast({:station_changed, s.id})
      {:ok, s}
    end
  end

  def update_station(actor, %Station{} = s, attrs) do
    with {:ok, s} <- s |> Station.changeset(attrs) |> Repo.update() do
      Audit.log(actor, "station.update", s, stringify(attrs))
      broadcast({:station_changed, s.id})
      {:ok, s}
    end
  end

  def touch_station(%Station{id: id}, at) do
    from(s in Station, where: s.id == ^id) |> Repo.update_all(set: [last_seen_at: at])
  end

  ## Meters

  def list_meters(opts \\ []) do
    q = from m in Meter, order_by: [asc: m.name], preload: :station
    q = if Keyword.get(opts, :active_only, true), do: where(q, [m], m.active), else: q
    q = if sid = opts[:station_id], do: where(q, [m], m.station_id == ^sid), else: q
    q = if kind = opts[:kind], do: where(q, [m], m.kind == ^kind), else: q
    Repo.all(q)
  end

  def get_meter!(id), do: Repo.get!(Meter, id) |> Repo.preload(:station)
  def change_meter(%Meter{} = m, attrs \\ %{}), do: Meter.changeset(m, attrs)

  def create_meter(actor, attrs) do
    with {:ok, m} <- %Meter{} |> Meter.changeset(attrs) |> Repo.insert() do
      Audit.log(actor, "meter.create", m, Map.take(m, [:name, :serial, :kind, :channel]))
      broadcast({:station_changed, m.station_id})
      {:ok, m}
    end
  end

  def update_meter(actor, %Meter{} = m, attrs) do
    with {:ok, m} <- m |> Meter.changeset(attrs) |> Repo.update() do
      Audit.log(actor, "meter.update", m, stringify(attrs))
      broadcast({:station_changed, m.station_id})
      {:ok, m}
    end
  end

  @doc """
  Records a meter swap: the old meter is retired with its final reading, and a
  new meter takes over the same channel, sales point / building and station
  inlet role, starting from its own start reading. Usage stays correct because
  each meter's consumption is computed from its own readings.
  """
  def replace_meter(actor, %Meter{} = old, end_reading_l, new_attrs) do
    now = DateTime.utc_now(:second)

    Repo.transaction(fn ->
      {:ok, old} =
        old
        |> Ecto.Changeset.change(active: false, end_reading_l: Decimal.new("#{end_reading_l}"), removed_at: now)
        |> Repo.update()

      attrs =
        new_attrs
        |> stringify()
        |> Map.merge(%{
          "station_id" => old.station_id,
          "kind" => old.kind,
          "channel" => old.channel,
          "has_valve" => old.has_valve,
          "replaces_meter_id" => old.id
        })

      new =
        case %Meter{} |> Meter.changeset(attrs) |> Repo.insert() do
          {:ok, m} -> m
          {:error, cs} -> Repo.rollback(cs)
        end

      from(sp in SalesPoint, where: sp.meter_id == ^old.id) |> Repo.update_all(set: [meter_id: new.id])

      from(b in BuildingAccount, where: b.meter_id == ^old.id)
      |> Repo.update_all(set: [meter_id: new.id, last_billed_reading_l: new.start_reading_l,
        last_charged_reading_l: new.start_reading_l])

      from(s in Station, where: s.inlet_meter_id == ^old.id) |> Repo.update_all(set: [inlet_meter_id: new.id])

      Audit.log(actor, "meter.replace", new, %{old_meter_id: old.id, old_end_reading_l: end_reading_l,
        new_start_reading_l: new.start_reading_l})

      broadcast({:station_changed, old.station_id})
      new
    end)
  end

  ## Sales points

  def list_sales_points(station_id \\ nil) do
    q = from sp in SalesPoint, order_by: sp.name, preload: [:meter, :station]
    q = if station_id, do: where(q, [sp], sp.station_id == ^station_id), else: q
    Repo.all(q)
  end

  def get_sales_point!(id), do: Repo.get!(SalesPoint, id) |> Repo.preload([:meter, :station])
  def change_sales_point(%SalesPoint{} = sp, attrs \\ %{}), do: SalesPoint.changeset(sp, attrs)

  def create_sales_point(actor, attrs) do
    with {:ok, sp} <- %SalesPoint{} |> SalesPoint.changeset(attrs) |> Repo.insert() do
      Audit.log(actor, "sales_point.create", sp, Map.take(sp, [:name, :kind]))
      broadcast({:station_changed, sp.station_id})
      {:ok, sp}
    end
  end

  def update_sales_point(actor, %SalesPoint{} = sp, attrs) do
    with {:ok, sp} <- sp |> SalesPoint.changeset(attrs) |> Repo.update() do
      Audit.log(actor, "sales_point.update", sp, stringify(attrs))
      {:ok, sp}
    end
  end

  ## Building accounts

  def list_building_accounts(opts \\ []) do
    q = from b in BuildingAccount, order_by: b.name, preload: [:station, :meter]
    q = if sid = opts[:station_id], do: where(q, [b], b.station_id == ^sid), else: q
    q = if Keyword.get(opts, :active_only, false), do: where(q, [b], b.active), else: q
    Repo.all(q)
  end

  def get_building_account!(id), do: Repo.get!(BuildingAccount, id) |> Repo.preload([:station, :meter])

  def get_building_account_by_number(nil), do: nil

  def get_building_account_by_number(num) do
    Repo.get_by(BuildingAccount, account_number: num |> String.trim() |> String.upcase())
  end

  def change_building_account(%BuildingAccount{} = b, attrs \\ %{}), do: BuildingAccount.changeset(b, attrs)

  def create_building_account(actor, attrs) do
    cs = %BuildingAccount{} |> BuildingAccount.changeset(attrs)

    # Start billing from the meter's current register so past water is not billed.
    cs =
      case Ecto.Changeset.get_field(cs, :meter_id) do
        nil -> cs
        meter_id ->
          start = current_register(meter_id)
          cs
          |> Ecto.Changeset.put_change(:last_billed_reading_l, start)
          |> Ecto.Changeset.put_change(:last_charged_reading_l, start)
          |> Ecto.Changeset.put_change(:last_billed_at, DateTime.utc_now(:second))
      end

    with {:ok, b} <- Repo.insert(cs) do
      Audit.log(actor, "building.create", b, Map.take(b, [:name, :account_number, :billing_mode]))
      broadcast({:station_changed, b.station_id})
      {:ok, b}
    end
  end

  def update_building_account(actor, %BuildingAccount{} = b, attrs) do
    with {:ok, updated} <- b |> BuildingAccount.changeset(attrs) |> Repo.update() do
      updated = maybe_reset_meter_baseline(b, updated)
      Audit.log(actor, "building.update", updated, stringify(attrs))
      broadcast({:station_changed, updated.station_id})
      {:ok, updated}
    end
  end

  defp maybe_reset_meter_baseline(%{meter_id: same}, %{meter_id: same} = b), do: b

  defp maybe_reset_meter_baseline(_old, %{meter_id: nil} = b), do: b

  defp maybe_reset_meter_baseline(_old, b) do
    start = current_register(b.meter_id)

    b
    |> Ecto.Changeset.change(last_billed_reading_l: start, last_charged_reading_l: start)
    |> Repo.update!()
  end

  defp current_register(meter_id) do
    m = Repo.get!(Meter, meter_id)
    m.last_reading_l || m.start_reading_l
  end

  defp stringify(attrs) when is_map(attrs) do
    Map.new(attrs, fn {k, v} -> {to_string(k), v} end) |> Map.drop(["password"])
  end
end
