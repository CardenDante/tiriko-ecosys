defmodule Tiriko.WaterBalanceTest do
  use Tiriko.DataCase, async: false
  import Tiriko.NetworkFixtures
  alias Tiriko.{Metering, Network, WaterBalance}

  test "two-level balance" do
    o = admin_fixture()
    main = station_fixture(o, %{"kind" => "main"})
    a = station_fixture(o)
    bore = meter_fixture(o, main, %{"kind" => "borehole", "has_valve" => false})
    main_tap = meter_fixture(o, main, %{"kind" => "sales_point"})
    {:ok, _} = Network.create_sales_point(o, %{"station_id" => main.id, "meter_id" => main_tap.id, "name" => "Tap", "kind" => "jerrican"})
    inlet = meter_fixture(o, a, %{"kind" => "inlet", "has_valve" => false})
    bld = meter_fixture(o, a, %{"kind" => "building"})

    t0 = ~U[2026-12-01 00:00:00Z]
    t1 = ~U[2026-12-01 10:00:00Z]

    for {m, from, to} <- [{bore, 0, 10_000}, {main_tap, 0, 1_000}, {inlet, 0, 8_000}, {bld, 0, 6_000}] do
      {:ok, _, _} = Metering.ingest(Network.get_meter!(m.id), t0, from)
      {:ok, _, _} = Metering.ingest(Network.get_meter!(m.id), t1, to)
    end

    %{stations: st} = WaterBalance.compute(t0, t1)
    # Main: 10 000 pumped − 1 000 sold − 8 000 received = 1 000 lost (10%)
    assert Decimal.equal?(st[main.id].loss_l, 1_000)
    assert Decimal.equal?(st[main.id].loss_pct, 10)
    # Station A: 8 000 received − 6 000 to buildings = 2 000 lost (25%)
    assert Decimal.equal?(st[a.id].loss_l, 2_000)
    assert Decimal.equal?(st[a.id].loss_pct, 25)
    assert Decimal.equal?(st[main.id].jerrican_l, 1_000)
  end
end
