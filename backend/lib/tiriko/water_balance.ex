defmodule Tiriko.WaterBalance do
  @moduledoc """
  Two-level water balance, from meter readings.

    Main station: pumped from the borehole
                  vs. water sold at the main station + water received by all stations
                  → losses in the main tanks and supply lines.
    Station:      water received at the inlet
                  vs. jerricans + trucks + buildings
                  → losses inside the station.
  """
  import Ecto.Query
  alias Tiriko.{Repo, Metering, Network, Settings, Alerts}
  alias Tiriko.Network.{Meter, SalesPoint, Station}

  @zero Decimal.new(0)

  @doc "Balance for every station between `from` and `to` (UTC)."
  def compute(from, to) do
    stations = Network.list_stations(active_only: true)
    meters = Repo.all(from m in Meter, where: m.station_id in ^Enum.map(stations, & &1.id))
    sp_kinds = Repo.all(from sp in SalesPoint, select: {sp.meter_id, sp.kind}) |> Map.new()
    used = Metering.usage(Enum.map(meters, & &1.id), from, to)

    by_station =
      Map.new(stations, fn s ->
        ms = Enum.filter(meters, &(&1.station_id == s.id))
        sum = fn pred -> ms |> Enum.filter(pred) |> Enum.map(&Map.get(used, &1.id, @zero)) |> sum() end

        jerrican = sum.(&(&1.kind == "sales_point" and sp_kinds[&1.id] == "jerrican"))
        truck = sum.(&(&1.kind == "sales_point" and sp_kinds[&1.id] == "truck"))
        buildings = sum.(&(&1.kind == "building"))
        inflow = if s.kind == "main", do: sum.(&(&1.kind == "borehole")), else: sum.(&(&1.kind == "inlet"))

        {s.id, %{station: s, inflow_l: inflow, jerrican_l: jerrican, truck_l: truck, building_l: buildings,
                 sold_l: Enum.reduce([jerrican, truck, buildings], @zero, &Decimal.add/2)}}
      end)

    received_by_stations =
      by_station |> Map.values() |> Enum.reject(&(&1.station.kind == "main")) |> Enum.map(& &1.inflow_l) |> sum()

    by_station =
      Map.new(by_station, fn {id, b} ->
        out = if b.station.kind == "main", do: Decimal.add(b.sold_l, received_by_stations), else: b.sold_l
        {id, Map.merge(b, loss(b.inflow_l, out)) |> Map.put(:out_l, out)}
      end)

    %{stations: by_station, received_by_stations_l: received_by_stations}
  end

  defp loss(inflow, out) do
    loss = Decimal.sub(inflow, out)

    pct =
      if Decimal.gt?(inflow, 0),
        do: loss |> Decimal.mult(100) |> Decimal.div(inflow) |> Decimal.round(1),
        else: nil

    %{loss_l: loss, loss_pct: pct}
  end

  defp sum(list), do: Enum.reduce(list, @zero, &Decimal.add/2)

  @doc "Daily check: raise a loss alert where yesterday's losses jumped above the limit."
  def check_losses do
    today = Settings.local_today()
    from = Settings.local_midnight_utc(Date.add(today, -1))
    to = Settings.local_midnight_utc(today)
    limit = Decimal.new(Settings.get("loss_alert_percent"))

    for {_id, %{loss_pct: pct, station: %Station{} = s}} <- compute(from, to).stations,
        pct && Decimal.gt?(pct, limit) do
      Alerts.raise_alert(:loss_spike, station_id: s.id,
        dedupe_key: "loss_spike:#{s.id}:#{Date.add(today, -1)}",
        message: "#{s.name}: losses #{pct}% yesterday (limit #{limit}%). Check for a leak, theft or illegal connection.")
    end

    :ok
  end
end
