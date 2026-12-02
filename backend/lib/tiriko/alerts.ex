defmodule Tiriko.Alerts do
  @moduledoc """
  Alerts for the owner: no water pumped from the borehole, flow at night at a
  customer, controller offline, valve did not move, meter tamper, losses,
  unmatched payments.

  The same problem raises only one open alert (`dedupe_key`). New alerts are
  pushed live to the app over Phoenix Channels and sent by SMS to the owner
  phones in settings.
  """
  import Ecto.Query
  alias Tiriko.{Repo, Settings, Messaging}
  alias Tiriko.Alerts.Alert

  @topic "alerts"
  def subscribe, do: Phoenix.PubSub.subscribe(Tiriko.PubSub, @topic)

  def raise_alert(kind, opts) do
    kind = to_string(kind)
    meter = opts[:meter]
    station_id = opts[:station_id] || (meter && meter.station_id)
    meter_id = meter && meter.id
    key = opts[:dedupe_key] || "#{kind}:#{meter_id || station_id || "global"}"
    now = DateTime.utc_now(:second)

    {count, rows} =
      Repo.insert_all(
        Alert,
        [%{id: Ecto.UUID.generate(), kind: kind, severity: opts[:severity] || "warning",
           message: opts[:message], station_id: station_id, meter_id: meter_id,
           dedupe_key: key, status: "open", inserted_at: now, updated_at: now}],
        on_conflict: :nothing,
        conflict_target: {:unsafe_fragment, "(dedupe_key) WHERE status = 'open'"},
        returning: true
      )

    case {count, rows} do
      {1, [alert]} ->
        notify(alert)
        {:ok, alert}

      _ ->
        {:ok, :already_open}
    end
  end

  defp notify(alert) do
    Phoenix.PubSub.broadcast(Tiriko.PubSub, @topic, {:alert, alert.id})
    Tiriko.Push.notify_owners("Alert: #{humanize(alert.kind)}", alert.message, %{alert_id: alert.id})

    if alert.severity in ["warning", "critical"] do
      for phone <- List.wrap(Settings.get("owner_alert_phones")) do
        Messaging.send_sms(phone, "#{Settings.get("business_name")} ALERT: #{alert.message}", purpose: "alert")
      end
    end
  end

  def list_alerts(opts \\ []) do
    q = from a in Alert, order_by: [desc: a.inserted_at], preload: [:station, :meter, :handled_by]
    q = if s = opts[:status], do: where(q, [a], a.status == ^s), else: q
    q = if sid = opts[:station_id], do: where(q, [a], a.station_id == ^sid), else: q
    q = limit(q, ^Keyword.get(opts, :limit, 100))
    Repo.all(q)
  end

  def count_open, do: Repo.aggregate(from(a in Alert, where: a.status == "open"), :count)

  def get_alert!(id), do: Repo.get!(Alert, id)

  def handle(actor, %Alert{} = alert, status) when status in ["acknowledged", "resolved"] do
    {:ok, alert} =
      alert
      |> Ecto.Changeset.change(status: status, handled_by_id: actor.id, handled_at: DateTime.utc_now(:second))
      |> Repo.update()

    Tiriko.Audit.log(actor, "alert.#{status}", alert, %{kind: alert.kind})
    Phoenix.PubSub.broadcast(Tiriko.PubSub, @topic, {:alert, alert.id})
    {:ok, alert}
  end

  @doc "Resolve any open alert for a problem that has cleared (e.g. controller back online)."
  def resolve_by_key(key, actor \\ nil) do
    {n, _} =
      from(a in Alert, where: a.dedupe_key == ^key and a.status in ["open", "acknowledged"])
      |> Repo.update_all(set: [status: "resolved", handled_at: DateTime.utc_now(:second),
        handled_by_id: actor && actor.id])

    if n > 0, do: Phoenix.PubSub.broadcast(Tiriko.PubSub, @topic, {:alert, key})
    n
  end

  def humanize(kind), do: kind |> String.replace("_", " ") |> String.capitalize()
end
