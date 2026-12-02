defmodule Tiriko.Dashboard do
  @moduledoc "Today at a glance — all stations and each one."
  import Ecto.Query
  alias Tiriko.{Repo, Settings, WaterBalance, Billing, Alerts}
  alias Tiriko.Payments.Payment
  alias Tiriko.Sales.Sale
  alias Tiriko.Network.BuildingAccount

  @zero Decimal.new(0)

  def today, do: for_date(Settings.local_today())

  def for_date(%Date{} = date) do
    from = Settings.local_midnight_utc(date)
    to = Enum.min([Settings.local_midnight_utc(Date.add(date, 1)), DateTime.utc_now(:second)], DateTime)
    balance = WaterBalance.compute(from, to)
    money = money_by_station(from, to)

    stations =
      balance.stations
      |> Map.values()
      |> Enum.sort_by(&{&1.station.kind != "main", &1.station.name})
      |> Enum.map(fn b ->
        b
        |> Map.put(:collected, Map.get(money, b.station.id, @zero))
        |> Map.put(:online, online?(b.station))
      end)

    main = Enum.find(stations, &(&1.station.kind == "main"))

    %{
      date: date,
      pumped_l: (main && main.inflow_l) || @zero,
      received_by_stations_l: balance.received_by_stations_l,
      jerrican_l: total(stations, :jerrican_l),
      truck_l: total(stations, :truck_l),
      building_l: total(stations, :building_l),
      collected: Map.values(money) |> Enum.reduce(@zero, &Decimal.add/2),
      unpaid: Billing.total_unpaid(),
      open_alerts: Alerts.count_open(),
      unmatched_payments: Repo.aggregate(from(p in Payment, where: p.status == "unmatched"), :count),
      stations: stations
    }
  end

  defp online?(%{last_seen_at: nil}), do: false

  defp online?(%{last_seen_at: t}),
    do: DateTime.diff(DateTime.utc_now(), t) < Settings.get("controller_offline_minutes") * 60

  defp total(stations, key), do: stations |> Enum.map(&Map.get(&1, key)) |> Enum.reduce(@zero, &Decimal.add/2)

  # Money in, per station: building payments + completed jerrican/truck sales.
  defp money_by_station(from, to) do
    buildings =
      from(p in Payment, join: b in BuildingAccount, on: b.id == p.building_account_id,
        where: p.received_at >= ^from and p.received_at < ^to,
        group_by: b.station_id, select: {b.station_id, sum(p.amount)})
      |> Repo.all()

    sales =
      from(s in Sale, where: s.status in ["dispensing", "completed"] and s.inserted_at >= ^from and s.inserted_at < ^to,
        group_by: s.station_id, select: {s.station_id, sum(s.amount)})
      |> Repo.all()

    Enum.reduce(buildings ++ sales, %{}, fn {sid, amt}, acc ->
      Map.update(acc, sid, amt, &Decimal.add(&1, amt))
    end)
  end
end
