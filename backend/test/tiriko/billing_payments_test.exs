defmodule Tiriko.BillingPaymentsTest do
  use Tiriko.DataCase, async: false
  import Tiriko.NetworkFixtures
  alias Tiriko.{Billing, Payments, Metering, Network, Repo, Settings}
  alias Tiriko.Billing.Bill

  setup do
    owner = admin_fixture()
    station = station_fixture(owner)
    tariff_fixture(owner, "building", 200, 100)
    meter = meter_fixture(owner, station, %{"channel" => "b"})
    building = building_fixture(owner, station, meter, %{"account_number" => "a12"})
    %{owner: owner, station: station, meter: meter, building: building}
  end

  defp read(meter, %DateTime{} = t, l) do
    {:ok, _, _} = Metering.ingest(Network.get_meter!(meter.id), t, l)
  end

  test "account numbers are stored upper case", %{building: b} do
    assert b.account_number == "A12"
    assert Network.get_building_account_by_number(" a12 ").id == b.id
  end

  test "monthly bill uses readings up to local midnight and is created once", %{meter: m, building: b} do
    read(m, ~U[2026-10-31 20:00:00Z], 0)
    read(m, ~U[2026-11-15 10:00:00Z], 5_000)
    # 23:30 Nairobi on 30 Nov is still November.
    read(m, ~U[2026-11-30 20:30:00Z], 12_000)
    # 00:30 Nairobi on 1 Dec belongs to December.
    read(m, ~U[2026-11-30 21:30:00Z], 13_000)

    [bill] = Billing.generate_monthly_bills({2026, 11})
    assert Decimal.equal?(bill.volume_l, 12_000)
    # 12 m3 x 200 + 100 fixed
    assert Decimal.equal?(bill.amount, 2_500)
    assert bill.number == "B202611-A12"
    assert Billing.generate_monthly_bills({2026, 11}) == []

    acct = Network.get_building_account!(b.id)
    assert Decimal.equal?(acct.last_billed_reading_l, 12_000)
    assert Decimal.equal?(Billing.account_balance(acct), 2_500)
  end

  test "C2B payment pays oldest bills first, extra becomes credit; same code never twice", %{meter: m, building: b} do
    read(m, ~U[2026-09-30 20:00:00Z], 0)
    read(m, ~U[2026-10-20 10:00:00Z], 1_000)
    read(m, ~U[2026-11-20 10:00:00Z], 2_000)
    [oct] = Billing.generate_monthly_bills({2026, 10})
    [nov] = Billing.generate_monthly_bills({2026, 11})
    assert Decimal.equal?(oct.amount, 300)

    params = %{"TransID" => "SAB1234XYZ", "TransAmount" => "450.00", "MSISDN" => "254712345678",
      "BillRefNumber" => "a12", "FirstName" => "Jane", "TransTime" => "20261202101500"}

    {:ok, p} = Payments.record_c2b(params)
    assert p.status == "matched"
    assert p.building_account_id == b.id
    assert p.received_at == ~U[2026-12-02 07:15:00Z]

    assert Repo.get!(Bill, oct.id).status == "paid"
    nov = Repo.get!(Bill, nov.id)
    assert nov.status == "partial"
    assert Decimal.equal?(nov.paid_amount, 150)

    assert {:ok, :duplicate} = Payments.record_c2b(params)
    assert Decimal.equal?(Billing.account_balance(Network.get_building_account!(b.id)), 150)

    {:ok, _} = Payments.record_c2b(%{params | "TransID" => "SAB9999XYZ", "TransAmount" => "200"})
    acct = Network.get_building_account!(b.id)
    assert Decimal.equal?(acct.credit_balance, 50)
    assert Decimal.equal?(Billing.account_balance(acct), -50)
  end

  test "credit on the account is used against the next bill", %{owner: o, meter: m, building: b} do
    {:ok, _} = Payments.record_cash(o, b, 1_000)
    read(m, ~U[2026-11-10 10:00:00Z], 1_000)
    [bill] = Billing.generate_monthly_bills({2026, 11})
    bill = Repo.get!(Bill, bill.id)
    assert bill.status == "paid"
    assert Decimal.equal?(Network.get_building_account!(b.id).credit_balance, 700)
  end

  test "unmatched payment goes to review, raises an alert, and can be assigned", %{owner: o, building: b} do
    {:ok, p} = Payments.record_c2b(%{"TransID" => "QWE1", "TransAmount" => "100", "BillRefNumber" => "wrong", "MSISDN" => "0711000000"})
    assert p.status == "unmatched"
    assert [%{kind: "unmatched_payment"}] = Tiriko.Alerts.list_alerts(status: "open")

    {:ok, p} = Payments.assign(o, p, b)
    assert p.status == "matched"
    assert Tiriko.Alerts.list_alerts(status: "open") == []
    assert {:error, :already_matched} = Payments.assign(o, p, b)
  end

  test "late penalty is added once", %{meter: m} do
    read(m, ~U[2026-11-10 10:00:00Z], 1_000)
    [bill] = Billing.generate_monthly_bills({2026, 11})
    later = Date.add(bill.due_date, 1)
    [b] = Billing.apply_late_penalties(later)
    # 5% of 300 = 15
    assert Decimal.equal?(b.penalty, 15)
    assert Decimal.equal?(b.amount, 315)
    assert Billing.apply_late_penalties(later) == []
  end

  test "station-specific tariff beats the default, by effective date", %{owner: o, station: s} do
    {:ok, _} = Billing.create_tariff(o, %{"kind" => "jerrican", "unit_price" => 5, "effective_from" => ~D[2026-01-01]})
    {:ok, _} = Billing.create_tariff(o, %{"kind" => "jerrican", "unit_price" => 7, "effective_from" => ~D[2026-06-01], "station_id" => s.id})
    {:ok, _} = Billing.create_tariff(o, %{"kind" => "jerrican", "unit_price" => 9, "effective_from" => ~D[2030-01-01], "station_id" => s.id})

    assert Decimal.equal?(Billing.current_tariff("jerrican", s.id, ~D[2026-03-01]).unit_price, 5)
    assert Decimal.equal?(Billing.current_tariff("jerrican", s.id, ~D[2026-07-01]).unit_price, 7)
    assert Decimal.equal?(Billing.current_tariff("jerrican", nil, ~D[2026-07-01]).unit_price, 5)
    t = Billing.current_tariff("jerrican", s.id, ~D[2026-07-01])
    # 7 KES per 20 L -> 60 L costs 21
    assert Decimal.equal?(Billing.price_for_litres(t, 60), 21)
  end

  test "attendants cannot set prices" do
    att = admin_fixture(%{"role" => "admin"})
    s = station_fixture(att)
    {:ok, a} = Tiriko.Accounts.create_user(att, %{"name" => "Att", "phone" => "0799000111", "password" => "correct horse battery", "role" => "attendant", "station_id" => s.id})
    assert {:error, :forbidden} = Billing.create_tariff(a, %{"kind" => "truck", "unit_price" => 1, "effective_from" => Settings.local_today()})
  end
end
