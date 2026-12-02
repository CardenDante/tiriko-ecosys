defmodule Tiriko.Payments do
  @moduledoc """
  Money received: M-Pesa Paybill (C2B), M-Pesa STK push, and cash.

  The same M-Pesa code is never credited twice: `payments.mpesa_code` is
  unique, and a repeated callback returns `{:ok, :duplicate}`.
  Payments whose account number matches no building go to the unmatched
  review list, where the owner assigns them with one tap.
  """
  import Ecto.Query
  alias Tiriko.{Repo, Audit, Billing, Network, Messaging, Settings}
  alias Tiriko.Payments.Payment
  alias Tiriko.Network.BuildingAccount

  @topic "payments"
  def subscribe, do: Phoenix.PubSub.subscribe(Tiriko.PubSub, @topic)

  @doc "Daraja C2B confirmation payload → payment."
  def record_c2b(%{"TransID" => code, "TransAmount" => amount} = params) do
    account = Network.get_building_account_by_number(params["BillRefNumber"])

    attrs = %{
      mpesa_code: code,
      method: "mpesa_c2b",
      amount: amount,
      phone: Tiriko.Phone.normalize(params["MSISDN"]),
      payer_name: [params["FirstName"], params["MiddleName"], params["LastName"]] |> Enum.reject(&(&1 in [nil, ""])) |> Enum.join(" "),
      account_ref: params["BillRefNumber"],
      received_at: parse_trans_time(params["TransTime"]),
      raw: params,
      building_account_id: account && account.id,
      status: if(account, do: "matched", else: "unmatched")
    }

    insert_and_apply(attrs, account, nil)
  end

  @doc "Cash payment recorded by owner, admin or attendant against a building account."
  def record_cash(actor, %BuildingAccount{} = account, amount, note \\ nil) do
    attrs = %{method: "cash", amount: amount, received_at: DateTime.utc_now(:second), status: "matched",
      building_account_id: account.id, recorded_by_id: actor.id, raw: %{"note" => note}}

    insert_and_apply(attrs, account, actor)
  end

  defp insert_and_apply(attrs, account, actor) do
    result =
      Repo.transaction(fn ->
        case %Payment{} |> Payment.changeset(attrs) |> Repo.insert() do
          {:ok, payment} ->
            if account, do: Billing.allocate(account, payment.amount)
            payment

          {:error, %Ecto.Changeset{errors: errors} = cs} ->
            if Keyword.has_key?(errors, :mpesa_code), do: Repo.rollback(:duplicate), else: Repo.rollback(cs)
        end
      end)

    case result do
      {:ok, payment} ->
        after_payment(payment, account, actor)
        {:ok, payment}

      {:error, :duplicate} ->
        {:ok, :duplicate}

      error ->
        error
    end
  end

  defp after_payment(payment, account, actor) do
    if actor, do: Audit.log(actor, "payment.#{payment.method}", payment, %{amount: payment.amount})

    if account do
      account = Network.get_building_account!(account.id)
      send_receipt(payment, account)
      Tiriko.Devices.payment_received(account)
    else
      Tiriko.Alerts.raise_alert(:unmatched_payment,
        message: "Unmatched M-Pesa payment #{payment.mpesa_code}: KES #{Billing.fmt(payment.amount)} " <>
          "from #{payment.phone}, account \"#{payment.account_ref}\"",
        dedupe_key: "unmatched:#{payment.id}", severity: "info")
    end

    Phoenix.PubSub.broadcast(Tiriko.PubSub, @topic, {:payment, payment.id})
  end

  defp send_receipt(payment, account) do
    to = account.phone || payment.phone

    if to do
      balance = Billing.account_balance(account)

      tail =
        cond do
          account.billing_mode == "prepaid" -> "Water credit: KES #{Billing.fmt(account.credit_balance)}."
          Decimal.gt?(balance, 0) -> "Balance due: KES #{Billing.fmt(balance)}."
          true -> "Account fully paid. Credit: KES #{Billing.fmt(Decimal.negate(balance))}."
        end

      Messaging.send_sms(to,
        "#{Settings.get("business_name")}: received KES #{Billing.fmt(payment.amount)} " <>
          "#{payment.mpesa_code && "(#{payment.mpesa_code}) "}for #{account.name} (#{account.account_number}). #{tail}",
        purpose: "receipt", building_account_id: account.id)
    end
  end

  @doc "Owner assigns an unmatched payment to a building with one tap."
  def assign(actor, %Payment{status: "unmatched"} = payment, %BuildingAccount{} = account) do
    result =
      Repo.transaction(fn ->
        payment =
          payment
          |> Ecto.Changeset.change(status: "matched", building_account_id: account.id, matched_by_id: actor.id)
          |> Repo.update!()

        Billing.allocate(account, payment.amount)
        payment
      end)

    with {:ok, payment} <- result do
      Audit.log(actor, "payment.assign", payment, %{building_account_id: account.id})
      Tiriko.Alerts.resolve_by_key("unmatched:#{payment.id}", actor)
      after_payment(payment, account, nil)
      {:ok, payment}
    end
  end

  def assign(_actor, _payment, _account), do: {:error, :already_matched}

  def get_payment!(id), do: Repo.get!(Payment, id) |> Repo.preload(:building_account)

  def list_payments(opts \\ []) do
    q = from p in Payment, order_by: [desc: p.received_at], preload: [:building_account, :recorded_by]
    q = if a = opts[:account_id], do: where(q, [p], p.building_account_id == ^a), else: q
    q = if s = opts[:status], do: where(q, [p], p.status == ^s), else: q
    q = if f = opts[:from], do: where(q, [p], p.received_at >= ^f), else: q
    q = if l = opts[:limit], do: limit(q, ^l), else: q
    Repo.all(q)
  end

  def total_received(from, to) do
    from(p in Payment, where: p.received_at >= ^from and p.received_at < ^to,
      select: coalesce(sum(p.amount), 0))
    |> Repo.one()
  end

  # Daraja TransTime is "YYYYMMDDHHmmss" in Nairobi time.
  defp parse_trans_time(<<y::binary-4, mo::binary-2, d::binary-2, h::binary-2, mi::binary-2, s::binary-2>>) do
    with {:ok, ndt} <- NaiveDateTime.from_iso8601("#{y}-#{mo}-#{d}T#{h}:#{mi}:#{s}") do
      ndt |> DateTime.from_naive!("Etc/UTC") |> DateTime.add(-3 * 3600)
    else
      _ -> DateTime.utc_now(:second)
    end
  end

  defp parse_trans_time(_), do: DateTime.utc_now(:second)
end
