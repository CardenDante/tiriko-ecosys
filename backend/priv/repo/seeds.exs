# mix run priv/repo/seeds.exs
#
# Creates the first admin from ADMIN_EMAIL / ADMIN_PASSWORD (if no admin exists).
# With DEMO=true it also creates the network from the device list:
# main station (borehole + main tanks), Station A, Station B, with their
# meters, sales points and buildings, and placeholder prices.
alias Tiriko.{Repo, Accounts, Network, Billing}
alias Tiriko.Accounts.User
import Ecto.Query

admin =
  case Repo.one(from u in User, where: u.role == "admin", limit: 1) do
    nil ->
      email = System.get_env("ADMIN_EMAIL") || raise "Set ADMIN_EMAIL and ADMIN_PASSWORD"
      password = System.get_env("ADMIN_PASSWORD") || raise "Set ADMIN_PASSWORD (12+ characters)"
      {:ok, u} = Accounts.create_user(nil, %{"name" => "Admin", "email" => email, "password" => password, "role" => "admin"})
      IO.puts("Created admin #{email}")
      u

    u ->
      u
  end

if System.get_env("DEMO") == "true" and Network.list_stations() == [] do
  today = Date.utc_today()

  st = fn attrs -> {:ok, s} = Network.create_station(admin, attrs); s end
  meter = fn attrs -> {:ok, m} = Network.create_meter(admin, Map.put(attrs, "install_date", today)); m end

  main = st.(%{"name" => "Main station", "code" => "main", "kind" => "main", "controller_id" => "uc300-main", "location" => "Borehole site"})
  a = st.(%{"name" => "Station A", "code" => "station-a", "kind" => "supplied", "controller_id" => "uc300-a"})
  b = st.(%{"name" => "Station B", "code" => "station-b", "kind" => "supplied", "controller_id" => "uc300-b"})

  bore = meter.(%{"station_id" => main.id, "name" => "Borehole outlet DN80", "serial" => "BBUWM-I-0001", "kind" => "borehole", "channel" => "ch1", "size_dn" => 80})
  {:ok, _} = Network.update_station(admin, main, %{"inlet_meter_id" => bore.id})

  sp = fn station, n, kind, ch, dn ->
    m = meter.(%{"station_id" => station.id, "name" => "#{n} meter", "serial" => "SQ-#{station.code}-#{ch}", "kind" => "sales_point", "channel" => ch, "size_dn" => dn, "has_valve" => true})
    {:ok, _} = Network.create_sales_point(admin, %{"station_id" => station.id, "meter_id" => m.id, "name" => n, "kind" => kind})
  end

  sp.(main, "Main jerrican tap", "jerrican", "ch2", 25)
  sp.(main, "Main truck point", "truck", "ch3", 40)

  for {s, letter} <- [{a, "A"}, {b, "B"}] do
    inlet = meter.(%{"station_id" => s.id, "name" => "Station #{letter} inlet", "serial" => "BBUWM-R-#{letter}", "kind" => "inlet", "channel" => "ch1", "size_dn" => 40})
    {:ok, _} = Network.update_station(admin, s, %{"inlet_meter_id" => inlet.id})
    sp.(s, "Jerrican tap #{letter}", "jerrican", "ch2", 25)
    sp.(s, "Truck point #{letter}", "truck", "ch3", 40)

    for {n, ch, mode} <- [{1, "ch4", "postpaid"}, {2, "ch5", "prepaid"}] do
      m = meter.(%{"station_id" => s.id, "name" => "Building #{letter}#{n} meter", "serial" => "SQ-#{s.code}-#{ch}", "kind" => "building", "channel" => ch, "size_dn" => 32, "has_valve" => true})
      {:ok, acct} = Network.create_building_account(admin, %{"station_id" => s.id, "meter_id" => m.id, "name" => "Building #{letter}#{n}",
        "account_number" => "#{letter}#{n}00#{n}", "billing_mode" => mode, "contact_person" => "Caretaker #{letter}#{n}"})
      if mode == "prepaid", do: {:ok, _} = Tiriko.Payments.record_cash(admin, acct, 2_000, "demo opening credit")
    end
  end

  # Placeholder prices — set the real ones in Tariffs.
  for {kind, price, fixed} <- [{"jerrican", 5, 0}, {"truck", 150, 0}, {"building", 200, 100}] do
    {:ok, _} = Billing.create_tariff(admin, %{"kind" => kind, "unit_price" => price, "fixed_charge" => fixed, "effective_from" => Date.add(today, -60)})
  end

  IO.puts("Demo network created: 3 stations, 13 meters, 6 sales points, 4 buildings.")

  # Five weeks of made-up readings, sales, bills and payments, plus demo logins.
  # Demo buildings have no phone numbers, so no SMS is sent.
  %{logins: logins} = Tiriko.Demo.history()
  for {role, email, password} <- logins, do: IO.puts("Demo #{role}: #{email} / #{password}")
end
