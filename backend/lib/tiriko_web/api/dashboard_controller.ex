defmodule TirikoWeb.API.DashboardController do
  use TirikoWeb, :controller
  alias TirikoWeb.API.Serializer, as: S

  def show(conn, params) do
    date =
      case Date.from_iso8601(params["date"] || "") do
        {:ok, d} -> d
        _ -> Tiriko.Settings.local_today()
      end

    alerts = Tiriko.Alerts.list_alerts(status: "open", limit: 20)
    json(conn, %{dashboard: S.dashboard(Tiriko.Dashboard.for_date(date)), alerts: Enum.map(alerts, &S.alert/1)})
  end
end
