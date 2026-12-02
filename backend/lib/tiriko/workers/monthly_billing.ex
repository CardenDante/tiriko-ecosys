defmodule Tiriko.Workers.MonthlyBilling do
  @moduledoc """
  Runs on the 1st of each month: bills last month for postpaid buildings and
  sends each bill by SMS. Args may name a period: %{"year" => 2026, "month" => 11}.
  """
  use Oban.Worker, queue: :billing, max_attempts: 3, unique: [period: 3600]
  alias Tiriko.{Billing, Messaging, Settings, Repo}

  @impl true
  def perform(%Oban.Job{args: args}) do
    {year, month} =
      case args do
        %{"year" => y, "month" => m} -> {y, m}
        _ -> previous_month(Settings.local_today())
      end

    for bill <- Billing.generate_monthly_bills({year, month}) do
      bill = Repo.preload(bill, :building_account)
      send_bill(bill)
    end

    :ok
  end

  def send_bill(bill) do
    acct = bill.building_account

    if acct.phone do
      balance = Billing.account_balance(acct)

      Messaging.send_sms(acct.phone,
        "#{Settings.get("business_name")} bill #{bill.number} for #{acct.name}, " <>
          "#{Calendar.strftime(bill.period_start, "%b %Y")}: #{Decimal.round(Decimal.div(bill.volume_l, 1000), 2)} m3, " <>
          "KES #{Billing.fmt(bill.amount)}. Total due KES #{Billing.fmt(balance)} by #{Calendar.strftime(bill.due_date, "%d %b")}. " <>
          "Pay via Paybill #{Settings.get("paybill_number")}, account #{acct.account_number}.",
        purpose: "bill", building_account_id: acct.id)

      Billing.mark_bill_sent(bill)
    end
  end

  defp previous_month(%Date{year: y, month: 1}), do: {y - 1, 12}
  defp previous_month(%Date{year: y, month: m}), do: {y, m - 1}
end
