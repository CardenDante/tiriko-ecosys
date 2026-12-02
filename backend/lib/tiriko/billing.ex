defmodule Tiriko.Billing do
  @moduledoc """
  Tariffs, monthly building bills, late penalties, prepaid credit, and
  applying money to an account.

  Postpaid accounts get one bill per calendar month. Money paid is applied to
  the oldest unpaid bills first; anything left over is kept as credit on the
  account and used against the next bill.

  Prepaid accounts hold `credit_balance`, which goes down as their meter
  reports usage.
  """
  import Ecto.Query
  alias Tiriko.{Repo, Audit, Metering, Settings, Messaging}
  alias Tiriko.Billing.{Tariff, Bill}
  alias Tiriko.Network.BuildingAccount

  @zero Decimal.new(0)

  ## Tariffs

  def list_tariffs do
    from(t in Tariff, order_by: [asc: t.kind, desc: t.effective_from], preload: [:station, :created_by])
    |> Repo.all()
  end

  def change_tariff(%Tariff{} = t, attrs \\ %{}), do: Tariff.changeset(t, attrs)

  def create_tariff(actor, attrs) do
    attrs = Map.new(attrs, fn {k, v} -> {to_string(k), v} end) |> Map.put("created_by_id", actor.id)

    with :ok <- owner_or_admin(actor),
         {:ok, t} <- %Tariff{} |> Tariff.changeset(attrs) |> Repo.insert() do
      Audit.log(actor, "tariff.create", t, %{kind: t.kind, station_id: t.station_id,
        unit_price: t.unit_price, fixed_charge: t.fixed_charge, effective_from: t.effective_from})
      {:ok, t}
    end
  end

  @doc "The tariff in force for `kind` at `station_id` on `date` (station-specific beats default)."
  def current_tariff(kind, station_id, date \\ Settings.local_today()) do
    q = from(t in Tariff, where: t.kind == ^kind and t.effective_from <= ^date)

    q =
      if station_id,
        do: where(q, [t], t.station_id == ^station_id or is_nil(t.station_id)),
        else: where(q, [t], is_nil(t.station_id))

    from(t in q,
      order_by: [desc_nulls_last: t.station_id, desc: t.effective_from, desc: t.inserted_at],
      limit: 1
    )
    |> Repo.one()
  end

  @doc "Price for `litres` at a sales point / building tariff, rounded to whole shillings up."
  def price_for_litres(%Tariff{} = t, litres) do
    litres |> Decimal.new() |> Decimal.mult(Tariff.price_per_litre(t)) |> Decimal.round(0, :up)
  end

  @doc "Litres that `amount` buys (rounded down to whole litres)."
  def litres_for_amount(%Tariff{} = t, amount) do
    amount |> Decimal.new() |> Decimal.div(Tariff.price_per_litre(t)) |> Decimal.round(0, :down)
  end

  ## Monthly bills

  @doc """
  Creates the bills for `{year, month}` for every active postpaid account with
  a meter. Safe to run twice: an account never gets two bills for one month.
  Returns the list of new bills.
  """
  def generate_monthly_bills({year, month}) do
    period_start = Date.new!(year, month, 1)
    period_end = Date.end_of_month(period_start)
    cutoff = Settings.local_midnight_utc(Date.add(period_end, 1))

    from(b in BuildingAccount,
      where: b.active and b.billing_mode == "postpaid" and not is_nil(b.meter_id)
    )
    |> Repo.all()
    |> Enum.flat_map(fn acct ->
      case create_bill(acct, period_start, period_end, cutoff) do
        {:ok, bill} -> [bill]
        _ -> []
      end
    end)
  end

  def create_bill(%BuildingAccount{} = acct, period_start, period_end, cutoff) do
    tariff = current_tariff("building", acct.station_id, period_end)

    if is_nil(tariff) do
      {:error, :no_tariff}
    else
      opening = acct.last_billed_reading_l || @zero
      closing = Metering.register_at(acct.meter_id, cutoff)
      volume = Decimal.max(Decimal.sub(closing, opening), @zero)
      water = volume |> Decimal.div(1000) |> Decimal.mult(tariff.unit_price) |> Decimal.round(2)
      amount = Decimal.add(water, tariff.fixed_charge)

      Repo.transaction(fn ->
        bill =
          %Bill{
            building_account_id: acct.id,
            number: "B#{Calendar.strftime(period_start, "%Y%m")}-#{acct.account_number}",
            period_start: period_start,
            period_end: period_end,
            opening_reading_l: opening,
            closing_reading_l: closing,
            volume_l: volume,
            unit_price: tariff.unit_price,
            water_charge: water,
            fixed_charge: tariff.fixed_charge,
            amount: amount,
            status: if(Decimal.equal?(amount, 0), do: "paid", else: "unpaid"),
            due_date: Date.add(Settings.local_today(), Settings.get("bill_due_days"))
          }
          |> Ecto.Changeset.change()
          |> Ecto.Changeset.unique_constraint([:building_account_id, :period_start])
          |> Ecto.Changeset.unique_constraint(:number)
          |> Repo.insert()
          |> case do
            {:ok, bill} -> bill
            {:error, _} -> Repo.rollback(:already_billed)
          end

        acct
        |> Ecto.Changeset.change(last_billed_reading_l: closing, last_billed_at: DateTime.utc_now(:second))
        |> Repo.update!()

        # Use any credit (overpayment) already on the account.
        acct = Repo.get!(BuildingAccount, acct.id)
        if Decimal.gt?(acct.credit_balance, 0), do: allocate(acct, @zero)

        Repo.get!(Bill, bill.id)
      end)
    end
  end

  @doc "Adds the late penalty once to every bill past its due date."
  def apply_late_penalties(today \\ Settings.local_today()) do
    pct = Settings.get("late_penalty_percent")

    from(b in Bill,
      where: b.status in ["unpaid", "partial"] and b.due_date < ^today and b.penalty == 0
    )
    |> Repo.all()
    |> Enum.map(fn bill ->
      penalty = bill |> Bill.balance() |> Decimal.mult(pct) |> Decimal.div(100) |> Decimal.round(0, :up)

      bill
      |> Ecto.Changeset.change(penalty: penalty, amount: Decimal.add(bill.amount, penalty))
      |> Repo.update!()
    end)
  end

  def mark_bill_sent(%Bill{} = bill) do
    bill |> Ecto.Changeset.change(sent_at: DateTime.utc_now(:second)) |> Repo.update!()
  end

  def list_bills(opts \\ []) do
    q = from b in Bill, order_by: [desc: b.period_start], preload: [building_account: :station]
    q = if a = opts[:account_id], do: where(q, [b], b.building_account_id == ^a), else: q
    q = if opts[:unpaid], do: where(q, [b], b.status in ["unpaid", "partial"]), else: q
    q = if l = opts[:limit], do: limit(q, ^l), else: q
    Repo.all(q)
  end

  def get_bill!(id), do: Repo.get!(Bill, id) |> Repo.preload(building_account: :station)

  @doc "What the account owes right now (unpaid bills minus credit). Negative = in credit."
  def account_balance(%BuildingAccount{id: id, credit_balance: credit}) do
    owed =
      from(b in Bill, where: b.building_account_id == ^id and b.status in ["unpaid", "partial"],
        select: coalesce(sum(b.amount - b.paid_amount), 0))
      |> Repo.one()

    Decimal.sub(owed, credit)
  end

  @doc "Total unpaid across all buildings."
  def total_unpaid do
    from(b in Bill, where: b.status in ["unpaid", "partial"],
      select: coalesce(sum(b.amount - b.paid_amount), 0))
    |> Repo.one()
  end

  @doc "Oldest unpaid due date for an account (for the overdue shut-off rule)."
  def oldest_overdue_due_date(account_id) do
    from(b in Bill, where: b.building_account_id == ^account_id and b.status in ["unpaid", "partial"],
      select: min(b.due_date))
    |> Repo.one()
  end

  ## Money in

  @doc """
  Applies `amount` received to an account. Must be called inside a transaction.
  Postpaid: oldest bills first, leftover becomes credit. Prepaid: all to credit.
  Returns the updated account.
  """
  def allocate(%BuildingAccount{} = acct, amount) do
    acct = Repo.one!(from b in BuildingAccount, where: b.id == ^acct.id, lock: "FOR UPDATE")
    available = Decimal.add(acct.credit_balance, Decimal.new(amount))

    available =
      if acct.billing_mode == "postpaid" do
        from(b in Bill,
          where: b.building_account_id == ^acct.id and b.status in ["unpaid", "partial"],
          order_by: [asc: b.period_start], lock: "FOR UPDATE")
        |> Repo.all()
        |> Enum.reduce(available, fn bill, left ->
          if Decimal.gt?(left, 0) do
            pay = Decimal.min(left, Bill.balance(bill))
            paid = Decimal.add(bill.paid_amount, pay)
            status = if Decimal.compare(paid, bill.amount) == :lt, do: "partial", else: "paid"
            bill |> Ecto.Changeset.change(paid_amount: paid, status: status) |> Repo.update!()
            Decimal.sub(left, pay)
          else
            left
          end
        end)
      else
        available
      end

    acct |> Ecto.Changeset.change(credit_balance: available) |> Repo.update!()
  end

  ## Prepaid

  @doc """
  Deducts the cost of `litres` from a prepaid account's credit. Returns
  `{:ok, account, previous_balance}`. Called by the station process whenever the
  building's meter reports more water used.
  """
  def charge_prepaid(%BuildingAccount{billing_mode: "prepaid"} = acct, litres) do
    with %Tariff{} = t <- current_tariff("building", acct.station_id) do
      cost = litres |> Decimal.mult(Tariff.price_per_litre(t)) |> Decimal.round(2)

      {1, [updated]} =
        from(b in BuildingAccount, where: b.id == ^acct.id, select: b)
        |> Repo.update_all(inc: [credit_balance: Decimal.negate(cost)])

      maybe_low_credit_warning(acct.credit_balance, updated)
      {:ok, updated, acct.credit_balance}
    else
      nil -> {:error, :no_tariff}
    end
  end

  def charge_prepaid(acct, _litres), do: {:ok, acct, acct.credit_balance}

  defp maybe_low_credit_warning(before, %BuildingAccount{} = acct) do
    threshold = Decimal.new(Settings.get("prepaid_low_credit_warning"))

    if Decimal.gt?(before, threshold) and not Decimal.gt?(acct.credit_balance, threshold) and acct.phone do
      Messaging.send_sms(acct.phone,
        "#{Settings.get("business_name")}: #{acct.name}, your water credit is low: KES #{fmt(acct.credit_balance)}. " <>
          "Top up via Paybill #{Settings.get("paybill_number")}, account #{acct.account_number}.",
        purpose: "low_credit", building_account_id: acct.id)
    end
  end

  ## Statement

  def statement(%BuildingAccount{id: id} = acct) do
    bills = list_bills(account_id: id)
    payments = Tiriko.Payments.list_payments(account_id: id)

    entries =
      Enum.map(bills, &%{date: &1.period_end, kind: :bill, ref: &1.number, debit: &1.amount, credit: nil}) ++
        Enum.map(payments, &%{date: DateTime.to_date(&1.received_at), kind: :payment,
          ref: &1.mpesa_code || "CASH", debit: nil, credit: &1.amount})

    %{account: acct, balance: account_balance(acct), entries: Enum.sort_by(entries, & &1.date, Date)}
  end

  def fmt(%Decimal{} = d), do: d |> Decimal.round(0) |> Decimal.to_string(:normal)
  def fmt(nil), do: "0"

  defp owner_or_admin(%{role: r}) when r in ~w(owner admin), do: :ok
  defp owner_or_admin(_), do: {:error, :forbidden}
end
