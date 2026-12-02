defmodule TirikoWeb.API.AlertController do
  use TirikoWeb, :controller
  alias Tiriko.Alerts
  alias TirikoWeb.API.Serializer, as: S

  def index(conn, p) do
    user = conn.assigns.current_user
    station = if user.role == "attendant", do: user.station_id, else: p["station_id"]
    json(conn, %{alerts: Alerts.list_alerts(status: p["status"], station_id: station) |> Enum.map(&S.alert/1)})
  end

  def update(conn, %{"id" => id, "status" => status}) when status in ["acknowledged", "resolved"] do
    {:ok, a} = Alerts.handle(conn.assigns.current_user, Alerts.get_alert!(id), status)
    json(conn, %{alert: S.alert(a)})
  end
end
