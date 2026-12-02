defmodule Tiriko.Workers.DailySupplyControl do
  @moduledoc """
  Every morning: adds late penalties, then applies the overdue-bill rule:
  warn `warning_before_shutoff_days` before, then close the supply once the
  oldest unpaid bill is `shutoff_after_overdue_days` past due. Buildings with
  auto shut-off disabled are never closed automatically.
  """
  use Oban.Worker, queue: :billing, max_attempts: 3
  import Ecto.Query
  alias Tiriko.{Repo, Billing, Settings, Messaging, Devices}
  alias Tiriko.Network.BuildingAccount

  @impl true
  def perform(_job) do
    today = Settings.local_today()
    Billing.apply_late_penalties(today)

    after_days = Settings.get("shutoff_after_overdue_days")
    warn_days = Settings.get("warning_before_shutoff_days")

    from(b in BuildingAccount,
      where: b.active and b.billing_mode == "postpaid" and b.auto_shutoff and b.supply_state == "open")
    |> Repo.all()
    |> Enum.each(fn acct ->
      with %Date{} = due <- Billing.oldest_overdue_due_date(acct.id) do
        shutoff_on = Date.add(due, after_days)
        days_left = Date.diff(shutoff_on, today)

        cond do
          days_left <= 0 ->
            Devices.set_supply(nil, acct, "close", "bill unpaid #{after_days} days after due date")

          days_left == warn_days and acct.phone ->
            Messaging.send_sms(acct.phone,
              "#{Settings.get("business_name")}: #{acct.name}, your water bill is overdue " <>
                "(KES #{Billing.fmt(Billing.account_balance(acct))}). Supply will be closed on " <>
                "#{Calendar.strftime(shutoff_on, "%d %b")} unless paid. Paybill #{Settings.get("paybill_number")}, " <>
                "account #{acct.account_number}.",
              purpose: "shutoff_warning", building_account_id: acct.id)

          true ->
            :ok
        end
      end
    end)

    :ok
  end
end
