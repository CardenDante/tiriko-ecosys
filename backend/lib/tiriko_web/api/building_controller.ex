defmodule TirikoWeb.API.BuildingController do
  use TirikoWeb, :controller
  alias Tiriko.{Network, Billing, Devices, Payments, Metering, Settings}
  alias TirikoWeb.API.Serializer, as: S

  action_fallback TirikoWeb.API.Fallback

  def index(conn, params) do
    accts = Network.list_building_accounts(station_id: params["station_id"], active_only: true)
    json(conn, %{buildings: Enum.map(accts, &S.building(&1, %{balance: S.num(Billing.account_balance(&1))}))})
  end

  def show(conn, %{"id" => id}) do
    with :ok <- can_see(conn.assigns.current_user, id) do
      b = Network.get_building_account!(id)
      st = Billing.statement(b)
      to = DateTime.utc_now(:second)
      from = Settings.local_midnight_utc(Date.add(Settings.local_today(), -30))

      json(conn, %{
        building: S.building(b, %{balance: S.num(st.balance)}),
        bills: b.id |> then(&Billing.list_bills(account_id: &1, limit: 24)) |> Enum.map(&S.bill/1),
        payments: Payments.list_payments(account_id: b.id, limit: 50) |> Enum.map(&S.payment/1),
        daily_use: if(b.meter_id, do: Metering.series(b.meter_id, "1 day", from, to) |> Enum.map(&%{at: &1.at, litres: S.num(&1.litres)}), else: []),
        valve_actions: if(b.meter_id, do: Devices.list_valve_actions(meter_id: b.meter_id, limit: 20) |> Enum.map(&S.valve_action/1), else: [])
      })
    end
  end

  @doc "Owner opens or closes a building's supply (the app asks for confirmation first)."
  def supply(conn, %{"id" => id, "action" => action} = p) when action in ["open", "close"] do
    with :ok <- owner_or_admin(conn) do
      b = Network.get_building_account!(id)
      reason = p["reason"] || "manual #{action} by #{conn.assigns.current_user.name}"

      with {:ok, va} <- Devices.set_supply(conn.assigns.current_user, b, action, reason) do
        json(conn, %{valve_action: S.valve_action(va)})
      end
    end
  end

  def cash(conn, %{"id" => id, "amount" => amount} = p) do
    b = Network.get_building_account!(id)

    with {:ok, payment} <- Payments.record_cash(conn.assigns.current_user, b, amount, p["note"]) do
      json(conn, %{payment: S.payment(payment)})
    end
  end

  def remind(conn, %{"id" => id}) do
    with :ok <- owner_or_admin(conn) do
      b = Network.get_building_account!(id)
      balance = Billing.account_balance(b)

      if b.phone && Decimal.gt?(balance, 0) do
        Tiriko.Messaging.send_sms(b.phone,
          "#{Settings.get("business_name")}: #{b.name}, your water account balance is KES #{Billing.fmt(balance)}. " <>
            "Pay via Paybill #{Settings.get("paybill_number")}, account #{b.account_number}.",
          purpose: "reminder", building_account_id: b.id)

        Tiriko.Audit.log(conn.assigns.current_user, "building.remind", b, %{balance: balance})
        json(conn, %{sent: true})
      else
        json(conn, %{sent: false})
      end
    end
  end

  defp can_see(%{role: "customer", building_account_id: own}, id) when own != id, do: {:error, :forbidden}
  defp can_see(_, _), do: :ok

  defp owner_or_admin(%{assigns: %{current_user: %{role: r}}}) when r in ~w(owner admin), do: :ok
  defp owner_or_admin(_), do: {:error, :forbidden}
end
