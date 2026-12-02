defmodule TirikoWeb.APITest do
  use TirikoWeb.ConnCase, async: false
  import Tiriko.NetworkFixtures

  setup do
    owner = admin_fixture(%{"phone" => "0722000111"})
    %{owner: owner}
  end

  defp login(conn, id) do
    conn |> post(~p"/api/auth/login", %{identifier: id, password: "correct horse battery"}) |> json_response(200)
  end

  test "login by phone or email, refresh rotates, dashboard needs a token", %{conn: conn, owner: o} do
    assert %{"access_token" => at, "refresh_token" => rt, "user" => %{"role" => "owner"}} = login(conn, "0722 000 111")
    assert %{"access_token" => _} = login(build_conn(), o.email)

    assert build_conn() |> get(~p"/api/dashboard") |> json_response(401)
    assert %{"dashboard" => %{"stations" => []}} =
             build_conn() |> put_req_header("authorization", "Bearer " <> at) |> get(~p"/api/dashboard") |> json_response(200)

    assert %{"refresh_token" => rt2} = build_conn() |> post(~p"/api/auth/refresh", %{refresh_token: rt}) |> json_response(200)
    assert rt2 != rt
    assert build_conn() |> post(~p"/api/auth/refresh", %{refresh_token: rt}) |> json_response(401)
  end

  test "wrong password is refused", %{conn: conn} do
    assert conn |> post(~p"/api/auth/login", %{identifier: "0722000111", password: "nope"}) |> json_response(401)
  end

  test "attendants cannot see the owner dashboard", %{owner: o} do
    s = station_fixture(o)
    {:ok, _} = Tiriko.Accounts.create_user(o, %{"name" => "Att", "phone" => "0799000222", "password" => "correct horse battery", "role" => "attendant", "station_id" => s.id})
    %{"access_token" => at} = login(build_conn(), "0799000222")
    assert build_conn() |> put_req_header("authorization", "Bearer " <> at) |> get(~p"/api/dashboard") |> json_response(403)
    assert %{"stations" => [_]} = build_conn() |> put_req_header("authorization", "Bearer " <> at) |> get(~p"/api/stations") |> json_response(200)
  end

  test "M-Pesa callbacks need the secret path", %{conn: conn} do
    body = %{"TransID" => "ABC1", "TransAmount" => "50", "BillRefNumber" => "X"}
    assert conn |> post("/api/mpesa/c2b/confirmation/wrong", body) |> response(404)
    assert %{"ResultCode" => "0"} = build_conn() |> post("/api/mpesa/c2b/confirmation/dev-callback-secret", body) |> json_response(200)
  end

  test "monthly report and owner valve command", %{owner: o} do
    s = station_fixture(o)
    m = meter_fixture(o, s, %{"kind" => "sales_point"})
    %{"access_token" => at} = login(build_conn(), o.email)
    auth = &put_req_header(&1, "authorization", "Bearer " <> at)

    assert %{"stations" => [_], "bills" => %{"count" => 0}} =
             build_conn() |> auth.() |> get(~p"/api/reports/monthly?month=2026-11") |> json_response(200)

    assert %{"valve_action" => %{"action" => "close", "status" => "sent"}} =
             build_conn() |> auth.() |> post(~p"/api/meters/#{m.id}/valve", %{action: "close"}) |> json_response(200)
  end
end
