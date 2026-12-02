defmodule Tiriko.DevicesTest do
  use Tiriko.DataCase, async: false
  import Tiriko.NetworkFixtures
  alias Tiriko.{Devices, Repo, Network}
  alias Tiriko.Devices.{Protocol, ValveAction}
  alias Tiriko.Metering.Reading

  describe "protocol" do
    test "decodes the normal format" do
      {:ok, [s]} = Protocol.decode(~s({"ts": 1764680000, "readings": {"ch1": 100.5}, "valves": {"ch2": "closed"}}))
      assert s.readings == %{"ch1" => 100.5}
      assert s.valves == %{"ch2" => "closed"}
      assert DateTime.to_unix(s.time) == 1_764_680_000
    end

    test "decodes flat UC300-style payloads and batches" do
      {:ok, [s]} = Protocol.decode(~s({"modbus_chn_1": 12.5, "devEUI": "abc", "ts": 1}))
      assert s.readings == %{"modbus_chn_1" => 12.5}

      {:ok, list} = Protocol.decode(~s({"batch": [{"ts": 1, "readings": {"a": 1}}, {"ts": 2, "readings": {"a": 2}}]}))
      assert length(list) == 2
    end

    test "rejects junk" do
      assert {:error, _} = Protocol.decode("not json")
    end
  end

  defp uplink_sync(station, payload) do
    Devices.handle_uplink(station.controller_id, Jason.encode!(payload))
    [{pid, _}] = Registry.lookup(Tiriko.Devices.Registry, station.controller_id)
    :sys.get_state(pid)
  end

  setup do
    owner = admin_fixture()
    station = station_fixture(owner)
    tariff_fixture(owner, "building", 200)
    %{owner: owner, station: station}
  end

  test "stores readings and ignores duplicates and unknown controllers", %{owner: o, station: s} do
    m = meter_fixture(o, s, %{"kind" => "inlet", "has_valve" => false, "channel" => "in"})
    uplink_sync(s, %{ts: 1_764_680_000, readings: %{"in" => 1000}})
    uplink_sync(s, %{ts: 1_764_680_000, readings: %{"in" => 1000}})
    uplink_sync(s, %{ts: 1_764_680_060, readings: %{"in" => 1050, "unknown" => 5}})

    assert Repo.aggregate(from(r in Reading, where: r.meter_id == ^m.id), :count) == 2
    assert Decimal.equal?(Network.get_meter!(m.id).last_reading_l, 1050)
    assert Network.get_station!(s.id).last_seen_at

    assert Devices.handle_uplink("no-such-controller", "{}") == :ok
  end

  test "late buffered reading does not move the register back", %{owner: o, station: s} do
    m = meter_fixture(o, s, %{"kind" => "inlet", "has_valve" => false, "channel" => "in"})
    uplink_sync(s, %{ts: 1_764_680_120, readings: %{"in" => 1100}})
    uplink_sync(s, %{ts: 1_764_680_060, readings: %{"in" => 1050}})
    assert Decimal.equal?(Network.get_meter!(m.id).last_reading_l, 1100)
    assert Repo.aggregate(from(r in Reading, where: r.meter_id == ^m.id), :count) == 2
  end

  test "prepaid credit goes down with use, and supply closes at zero", %{owner: o, station: s} do
    m = meter_fixture(o, s, %{"channel" => "b1"})
    b = building_fixture(o, s, m, %{"billing_mode" => "prepaid"})
    {:ok, _} = Tiriko.Payments.record_cash(o, b, 300)

    uplink_sync(s, %{ts: 1_764_680_000, readings: %{"b1" => 0}})
    # 1000 L at KES 200/m3 = KES 200
    uplink_sync(s, %{ts: 1_764_680_060, readings: %{"b1" => 1000}})
    assert Decimal.equal?(Network.get_building_account!(b.id).credit_balance, 100)
    assert Network.get_building_account!(b.id).supply_state == "open"

    uplink_sync(s, %{ts: 1_764_680_120, readings: %{"b1" => 1600}})
    acct = Network.get_building_account!(b.id)
    assert Decimal.equal?(acct.credit_balance, -20)
    assert acct.supply_state == "closed"
    assert [%ValveAction{action: "close", requested_by_id: nil}] = Repo.all(ValveAction)

    # Paying reopens the supply.
    {:ok, _} = Tiriko.Payments.record_cash(o, acct, 500)
    assert Network.get_building_account!(b.id).supply_state == "open"
    assert Repo.aggregate(from(v in ValveAction, where: v.action == "open"), :count) == 1
  end

  test "never closes automatically when auto shut-off is off", %{owner: o, station: s} do
    m = meter_fixture(o, s, %{"channel" => "b2"})
    b = building_fixture(o, s, m, %{"billing_mode" => "prepaid", "auto_shutoff" => "false"})
    assert {:error, :auto_shutoff_disabled} = Devices.set_supply(nil, b, "close", "test")
    # The owner still can.
    assert {:ok, _} = Devices.set_supply(o, b, "close", "test")
  end

  test "controller ack confirms the valve action", %{owner: o, station: s} do
    m = meter_fixture(o, s, %{"channel" => "v"})
    {:ok, va} = Devices.send_valve_command(o, m, "close", "test")
    uplink_sync(s, %{ts: 1_764_680_000, ack: %{id: va.id, result: "ok"}})

    va = Repo.get!(ValveAction, va.id)
    assert va.status == "confirmed"
    assert Network.get_meter!(m.id).valve_state == "closed"
  end

  test "valve command not confirmed is retried, then alerts", %{owner: o, station: s} do
    m = meter_fixture(o, s, %{"channel" => "v2"})
    {:ok, va} = Devices.send_valve_command(o, m, "open", "test")

    for _ <- 1..2, do: Tiriko.Workers.ConfirmValve.perform(%Oban.Job{args: %{"valve_action_id" => va.id}})
    assert Repo.get!(ValveAction, va.id).attempts == 3

    Tiriko.Workers.ConfirmValve.perform(%Oban.Job{args: %{"valve_action_id" => va.id}})
    assert Repo.get!(ValveAction, va.id).status == "failed"
    assert [%{kind: "valve_failed"}] = Tiriko.Alerts.list_alerts(status: "open")
  end
end
