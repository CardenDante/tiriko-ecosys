defmodule Tiriko.Devices.StationServer do
  @moduledoc """
  One process per station (controller). It keeps the station's live state,
  stores incoming readings, charges prepaid buildings for water used, watches
  for night flow and applies the prepaid shut-off rule.

  Processes are started on demand under `Tiriko.Devices.StationSupervisor`;
  if one crashes, only that station restarts.
  """
  use GenServer, restart: :transient
  require Logger

  import Ecto.Query
  alias Tiriko.{Repo, Metering, Billing, Settings, Alerts, Devices, Network}
  alias Tiriko.Devices.Protocol
  alias Tiriko.Network.{Meter, BuildingAccount}

  def start_link(%{controller_id: cid} = station),
    do: GenServer.start_link(__MODULE__, station, name: via(cid))

  def via(controller_id), do: {:via, Registry, {Tiriko.Devices.Registry, controller_id}}

  @impl true
  def init(station) do
    Network.subscribe()
    {:ok, load(%{station: station, night: %{}})}
  end

  defp load(state) do
    station = Repo.get!(Network.Station, state.station.id)
    meters = Repo.all(from m in Meter, where: m.station_id == ^station.id and m.active)

    accounts =
      Repo.all(from b in BuildingAccount, where: b.station_id == ^station.id and not is_nil(b.meter_id))
      |> Map.new(&{&1.meter_id, &1})

    %{state | station: station}
    |> Map.put(:meters, Map.new(meters, &{&1.channel, &1}))
    |> Map.put(:accounts, accounts)
  end

  @impl true
  def handle_cast({:uplink, payload}, state) do
    state =
      case Protocol.decode(payload) do
        {:ok, samples} ->
          samples |> Enum.sort_by(& &1.time, DateTime) |> Enum.reduce(state, &handle_sample/2)

        {:error, reason} ->
          Logger.warning("Station #{state.station.code}: bad uplink (#{reason}): #{inspect(payload)}")
          state
      end

    now = DateTime.utc_now(:second)
    Network.touch_station(state.station, now)
    Alerts.resolve_by_key("controller_offline:#{state.station.id}")
    Phoenix.PubSub.broadcast(Tiriko.PubSub, "station:#{state.station.id}", {:station_update, state.station.id})
    {:noreply, state}
  end

  @impl true
  def handle_info({:station_changed, id}, %{station: %{id: id}} = state) do
    new = load(state)

    if new.station.controller_id != state.station.controller_id or not new.station.active,
      do: {:stop, :normal, new},
      else: {:noreply, new}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp handle_sample(sample, state) do
    state =
      Enum.reduce(sample.readings, state, fn {channel, value}, st ->
        case Map.fetch(st.meters, channel) do
          {:ok, meter} ->
            {:ok, meter, delta} = Metering.ingest(meter, sample.time, value, sample.flow[channel])
            st = put_in(st.meters[channel], meter)
            if Decimal.gt?(delta, 0), do: on_usage(st, meter, delta, sample.time), else: st

          :error ->
            Logger.debug("Station #{st.station.code}: unknown channel #{channel}")
            st
        end
      end)

    Enum.each(sample.valves, fn {channel, valve_state} ->
      if meter = state.meters[channel], do: Devices.valve_state_reported(meter, valve_state)
    end)

    if sample.ack, do: Devices.command_acknowledged(sample.ack)
    state
  end

  defp on_usage(state, meter, litres, time) do
    case state.accounts[meter.id] do
      nil ->
        state

      account ->
        account = charge(account, litres)
        state = put_in(state.accounts[meter.id], account)
        check_night_flow(state, meter, account, litres, time)
    end
  end

  defp charge(%BuildingAccount{billing_mode: "prepaid"} = account, litres) do
    case Billing.charge_prepaid(account, litres) do
      {:ok, account, _before} ->
        if account.auto_shutoff and account.supply_state == "open" and
             not Decimal.gt?(account.credit_balance, 0) do
          Devices.set_supply(nil, account, "close", "prepaid credit used up")
        end

        Repo.get!(BuildingAccount, account.id)

      {:error, :no_tariff} ->
        Logger.error("No building tariff for station #{account.station_id}; prepaid not charged")
        account
    end
  end

  defp charge(account, _litres), do: account

  # Water flowing at a building in the small hours usually means a leak.
  defp check_night_flow(state, meter, account, litres, time) do
    local = DateTime.add(time, 3 * 3600)
    {from_h, to_h} = {Settings.get("night_flow_start_hour"), Settings.get("night_flow_end_hour")}

    if local.hour >= from_h and local.hour < to_h do
      date = DateTime.to_date(local)

      night =
        case state.night[meter.id] do
          {^date, l} -> Decimal.add(l, litres)
          _ -> litres
        end

      if Decimal.gt?(night, Settings.get("night_flow_min_litres")) do
        Alerts.raise_alert(:night_flow,
          meter: meter,
          dedupe_key: "night_flow:#{meter.id}:#{date}",
          message: "#{account.name}: #{Decimal.round(night, 0)} L used between #{from_h}:00 and #{to_h}:00. Possible leak.")
      end

      put_in(state.night[meter.id], {date, night})
    else
      state
    end
  end
end
