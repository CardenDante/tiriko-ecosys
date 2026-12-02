defmodule TirikoWeb.API.SettingsController do
  use TirikoWeb, :controller
  alias Tiriko.{Billing, Settings}
  alias TirikoWeb.API.Serializer, as: S

  action_fallback TirikoWeb.API.Fallback

  def show(conn, _), do: json(conn, %{settings: Settings.all(), tariffs: Enum.map(Billing.list_tariffs(), &S.tariff/1)})

  def update(conn, %{"settings" => map}) when is_map(map) do
    Enum.each(map, fn {k, v} -> Settings.put(conn.assigns.current_user, k, v) end)
    json(conn, %{settings: Settings.all()})
  end

  def create_tariff(conn, params) do
    with {:ok, t} <- Billing.create_tariff(conn.assigns.current_user, params) do
      json(conn, %{tariff: S.tariff(t)})
    end
  end
end
