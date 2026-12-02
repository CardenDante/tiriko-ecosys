defmodule Tiriko.Devices do
  @moduledoc """
  Field devices: routing controller uplinks to station processes, valve
  commands with confirmation, and building supply control.

  Every valve command is saved as a `ValveAction` (who, why, when sent, when
  confirmed). If the controller does not confirm in time, an Oban job resends
  it, and after the last try raises a "valve did not move" alert.
  """
  require Logger
  import Ecto.Query
  alias Tiriko.{Repo, Network, Audit, Alerts, Billing, Settings, Messaging}
  alias Tiriko.Devices.{StationServer, Protocol, Mqtt, ValveAction}
  alias Tiriko.Network.{Meter, BuildingAccount}

  ## Uplinks

  def handle_uplink(controller_id, payload) do
    case ensure_station_server(controller_id) do
      {:ok, pid} -> GenServer.cast(pid, {:uplink, payload})
      :unknown -> Logger.warning("Uplink from unknown controller #{controller_id}")
    end
  end

  def ensure_station_server(controller_id) do
    case Registry.lookup(Tiriko.Devices.Registry, controller_id) do
      [{pid, _}] ->
        {:ok, pid}

      [] ->
        case Network.get_station_by_controller(controller_id) do
          %{active: true} = station ->
            case DynamicSupervisor.start_child(Tiriko.Devices.StationSupervisor, {StationServer, station}) do
              {:ok, pid} -> {:ok, pid}
              {:error, {:already_started, pid}} -> {:ok, pid}
            end

          _ ->
            :unknown
        end
    end
  end

  ## Valve commands

  @doc """
  Sends an open/close command to a valve and records it.
  `actor` is the user (nil for automatic rules). `opts[:litres]` makes the
  controller close by itself after that many litres (pay-then-dispense).
  """
  def send_valve_command(actor, meter, action, reason, opts \\ [])

  def send_valve_command(actor, %Meter{has_valve: true} = meter, action, reason, opts)
      when action in ["open", "close"] do
    meter = Repo.preload(meter, :station)

    {:ok, va} =
      %ValveAction{
        station_id: meter.station_id,
        meter_id: meter.id,
        action: action,
        reason: reason,
        litres: opts[:litres],
        requested_by_id: actor && actor.id
      }
      |> Repo.insert()

    Audit.log(actor, "valve.#{action}", meter, %{reason: reason, valve_action_id: va.id,
      litres: opts[:litres], automatic: is_nil(actor)})

    va = transmit(va, meter)
    %{valve_action_id: va.id} |> Tiriko.Workers.ConfirmValve.new(schedule_in: Settings.get("valve_confirm_seconds")) |> Oban.insert!()
    {:ok, va}
  end

  def send_valve_command(_actor, %Meter{}, _action, _reason, _opts), do: {:error, :no_valve}

  @doc false
  def transmit(%ValveAction{} = va, %Meter{} = meter) do
    payload = Protocol.encode_command(%{id: va.id, action: va.action, channel: meter.channel, litres: va.litres})

    status =
      case meter.station.controller_id do
        nil -> "failed"
        cid ->
          case Mqtt.publish(Protocol.downlink_topic(cid), payload) do
            :ok -> "sent"
            {:ok, _ref} -> "sent"
            _ -> "failed"
          end
      end

    va
    |> Ecto.Changeset.change(status: status, sent_at: DateTime.utc_now(:second), attempts: va.attempts + 1)
    |> Repo.update!()
  end

  @doc "Controller acknowledged a command."
  def command_acknowledged(%{"id" => id} = ack) do
    with {:ok, _} <- Ecto.UUID.cast(id),
         %ValveAction{status: s} = va when s not in ["confirmed"] <- Repo.get(ValveAction, id) do
      if ack["result"] in [nil, "ok"] do
        va
        |> Ecto.Changeset.change(status: "confirmed", confirmed_at: DateTime.utc_now(:second))
        |> Repo.update!()

        meter = Repo.get!(Meter, va.meter_id)
        valve_state_reported(meter, if(va.action == "open", do: "open", else: "closed"))
        Alerts.resolve_by_key("valve_failed:#{va.meter_id}")
        Phoenix.PubSub.broadcast(Tiriko.PubSub, "valves", {:valve_confirmed, va.id, ack})
      else
        va |> Ecto.Changeset.change(status: "failed") |> Repo.update!()
      end
    end

    :ok
  end

  def command_acknowledged(_), do: :ok

  def valve_state_reported(%Meter{} = meter, state) do
    state = if state in ["open", "closed"], do: state, else: "unknown"

    if meter.valve_state != state do
      from(m in Meter, where: m.id == ^meter.id) |> Repo.update_all(set: [valve_state: state])
      Phoenix.PubSub.broadcast(Tiriko.PubSub, "station:#{meter.station_id}", {:station_update, meter.station_id})
    end

    :ok
  end

  def list_valve_actions(opts \\ []) do
    q = from v in ValveAction, order_by: [desc: v.inserted_at], preload: [:meter, :requested_by],
      limit: ^Keyword.get(opts, :limit, 100)

    q = if m = opts[:meter_id], do: where(q, [v], v.meter_id == ^m), else: q
    Repo.all(q)
  end

  ## Building supply control

  @doc """
  Opens or closes a building's supply. `actor` nil means an automatic rule.
  Automatic closes respect the account's `auto_shutoff` setting.
  """
  def set_supply(actor, %BuildingAccount{} = account, action, reason) when action in ["open", "close"] do
    account = Repo.preload(account, :meter, force: true)

    cond do
      is_nil(account.meter) or not account.meter.has_valve ->
        {:error, :no_valve}

      is_nil(actor) and action == "close" and not account.auto_shutoff ->
        {:error, :auto_shutoff_disabled}

      true ->
        with {:ok, va} <- send_valve_command(actor, account.meter, action, reason) do
          new_state = if action == "open", do: "open", else: "closed"
          account |> Ecto.Changeset.change(supply_state: new_state) |> Repo.update!()

          if action == "close" and is_nil(actor) and account.phone do
            Messaging.send_sms(account.phone,
              "#{Settings.get("business_name")}: water supply to #{account.name} has been closed (#{reason}). " <>
                "Pay via Paybill #{Settings.get("paybill_number")}, account #{account.account_number} to reopen.",
              purpose: "shutoff", building_account_id: account.id)
          end

          Phoenix.PubSub.broadcast(Tiriko.PubSub, "station:#{account.station_id}", {:station_update, account.station_id})
          {:ok, va}
        end
    end
  end

  @doc "Called after money reaches an account: reopen supply if the reason for closing is gone."
  def payment_received(%BuildingAccount{supply_state: "closed"} = account) do
    clear? =
      case account.billing_mode do
        "prepaid" -> Decimal.gt?(account.credit_balance, 0)
        "postpaid" -> not Decimal.gt?(Billing.account_balance(account), 0)
      end

    if clear?, do: set_supply(nil, account, "open", "payment received"), else: :ok
  end

  def payment_received(_account), do: :ok

  ## Health checks (run by Tiriko.Workers.HealthCheck)

  def check_health do
    now = DateTime.utc_now(:second)
    offline_after = Settings.get("controller_offline_minutes") * 60

    for station <- Network.list_stations(active_only: true), station.controller_id do
      if is_nil(station.last_seen_at) or DateTime.diff(now, station.last_seen_at) > offline_after do
        Alerts.raise_alert(:controller_offline, station_id: station.id, severity: "critical",
          dedupe_key: "controller_offline:#{station.id}",
          message: "#{station.name}: controller has not reported for over #{div(offline_after, 60)} minutes.")
      end
    end

    check_borehole(now)
    :ok
  end

  defp check_borehole(now) do
    window = Settings.get("no_borehole_flow_minutes")

    for meter <- Network.list_meters(kind: "borehole") do
      used = Tiriko.Metering.total_usage([meter.id], DateTime.add(now, -window * 60), now)

      if Decimal.equal?(used, 0) and meter.last_reading_at do
        Alerts.raise_alert(:no_borehole_flow, meter: meter, severity: "critical",
          message: "No water pumped from the borehole in the last #{window} minutes.")
      else
        Alerts.resolve_by_key("no_borehole_flow:#{meter.id}")
      end
    end
  end
end
