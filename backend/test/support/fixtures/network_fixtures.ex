defmodule Tiriko.NetworkFixtures do
  @moduledoc "Builds a small network for tests."
  alias Tiriko.{Network, Billing, Accounts}

  def admin_fixture(attrs \\ %{}) do
    {:ok, u} =
      Accounts.create_user(nil, Map.merge(%{"name" => "Owner", "email" => "owner#{System.unique_integer([:positive])}@example.com",
        "password" => "correct horse battery", "role" => "owner"}, attrs))

    u
  end

  def station_fixture(actor, attrs \\ %{}) do
    n = System.unique_integer([:positive])
    {:ok, s} = Network.create_station(actor, Map.merge(%{"name" => "S#{n}", "code" => "s#{n}", "kind" => "supplied", "controller_id" => "ctl#{n}"}, attrs))
    s
  end

  def meter_fixture(actor, station, attrs \\ %{}) do
    n = System.unique_integer([:positive])
    {:ok, m} = Network.create_meter(actor, Map.merge(%{"station_id" => station.id, "name" => "M#{n}", "serial" => "SER#{n}", "kind" => "building", "channel" => "ch#{n}", "has_valve" => true}, attrs))
    m
  end

  def building_fixture(actor, station, meter, attrs \\ %{}) do
    n = System.unique_integer([:positive])
    {:ok, b} = Network.create_building_account(actor, Map.merge(%{"station_id" => station.id, "meter_id" => meter.id, "name" => "B#{n}",
      "account_number" => "ACC#{n}", "billing_mode" => "postpaid", "phone" => "0712345678"}, attrs))
    b
  end

  def tariff_fixture(actor, kind, price, fixed \\ 0) do
    {:ok, t} = Billing.create_tariff(actor, %{"kind" => kind, "unit_price" => price, "fixed_charge" => fixed, "effective_from" => ~D[2020-01-01]})
    t
  end
end
