defmodule TirikoWeb.API.MoneyController do
  use TirikoWeb, :controller
  alias Tiriko.{Payments, Billing, Network}
  alias TirikoWeb.API.Serializer, as: S

  action_fallback TirikoWeb.API.Fallback

  def payments(conn, p) do
    list = Payments.list_payments(status: p["status"], limit: String.to_integer(p["limit"] || "100"))
    json(conn, %{payments: Enum.map(list, &S.payment/1)})
  end

  def assign(conn, %{"id" => id, "building_id" => bid}) do
    with {:ok, p} <- Payments.assign(conn.assigns.current_user, Payments.get_payment!(id), Network.get_building_account!(bid)) do
      json(conn, %{payment: S.payment(p)})
    end
  end

  def bills(conn, p) do
    list = Billing.list_bills(unpaid: p["unpaid"] == "true", account_id: p["building_id"], limit: 200)
    json(conn, %{bills: Enum.map(list, &S.bill/1), total_unpaid: S.num(Billing.total_unpaid())})
  end
end
