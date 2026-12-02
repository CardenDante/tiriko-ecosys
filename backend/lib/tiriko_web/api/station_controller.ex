defmodule TirikoWeb.API.StationController do
  use TirikoWeb, :controller
  alias Tiriko.{Network, Settings, WaterBalance, Billing}
  alias TirikoWeb.API.Serializer, as: S

  def index(conn, _) do
    json(conn, %{stations: Enum.map(visible_stations(conn.assigns.current_user), &S.station/1)})
  end

  def show(conn, %{"id" => id}) do
    with :ok <- can_see(conn.assigns.current_user, id) do
      s = Network.get_station_full!(id)
      today = Settings.local_today()
      bal = WaterBalance.compute(Settings.local_midnight_utc(today), DateTime.utc_now(:second)).stations[s.id]

      json(conn, %{
        station: S.station(s),
        today: bal && S.balance(bal),
        meters: Enum.map(s.meters, &S.meter/1),
        sales_points: Enum.map(s.sales_points, &S.sales_point/1),
        buildings: Enum.map(s.building_accounts, &S.building(&1, %{balance: S.num(Billing.account_balance(&1))})),
        tariffs: for(k <- ~w(jerrican truck building), t = Billing.current_tariff(k, s.id), into: %{}, do: {k, S.tariff(t)})
      })
    end
  end

  defp visible_stations(%{role: "attendant", station_id: sid}), do: [Network.get_station!(sid)]
  defp visible_stations(_), do: Network.list_stations(active_only: true)

  defp can_see(%{role: "attendant", station_id: sid}, id) when sid != id, do: {:error, :forbidden}
  defp can_see(%{role: "customer"}, _), do: {:error, :forbidden}
  defp can_see(_, _), do: :ok
end
