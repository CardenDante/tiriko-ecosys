defmodule Tiriko.Demo do
  @moduledoc """
  Fills the demo network (seeds with DEMO=true) with about five weeks of made-up
  history so every screen has something to show: hourly meter readings, jerrican
  and truck sales, last month's building bills, payments, prepaid top-ups,
  alerts, and one attendant and one customer login.

      Tiriko.Demo.history()

  Demo data never has phone numbers, so nothing is sent by SMS. Every M-Pesa
  code starts with "DEMO". Run it once, on a database that only holds the demo
  network.
  """
  import Ecto.Query
  alias Tiriko.{Repo, Accounts, Billing, Alerts, Settings}
  alias Tiriko.Network.{Station, Meter, SalesPoint, BuildingAccount}
  alias Tiriko.Payments.Payment
  alias Tiriko.Metering.Reading
  alias Tiriko.Sales.Sale

  @days 35

  def history(days \\ @days) do
    if Repo.exists?(Reading), do: raise("readings already exist; demo history is only for an empty network")

    :rand.seed(:exsss, {20, 26, 12})
    now = DateTime.utc_now(:second) |> Map.put(:minute, 0) |> Map.put(:second, 0)
    start = DateTime.add(now, -days * 86_400)
    hours = for h <- 1..(days * 24), do: DateTime.add(start, h * 3600)

    stations = Repo.all(Station) |> Map.new(&{&1.id, &1})
    meters = Repo.all(from m in Meter, where: m.active)
    points = Repo.all(SalesPoint) |> Map.new(&{&1.meter_id, &1})
    accounts = Repo.all(BuildingAccount) |> Map.new(&{&1.meter_id, &1})
    tariffs = %{"jerrican" => Billing.current_tariff("jerrican", nil), "truck" => Billing.current_tariff("truck", nil)}
    main = Enum.find(Map.values(stations), &(&1.kind == "main"))

    # Litres per meter per hour, plus the sales that make up the tap volumes.
    {flows, sales} =
      Enum.reduce(meters, {%{}, []}, fn m, {flows, sales} ->
        case {m.kind, points[m.id], accounts[m.id]} do
          {"sales_point", sp, _} when not is_nil(sp) ->
            {vols, s} = sales_for(sp, stations[sp.station_id], hours, tariffs[sp.kind])
            {Map.put(flows, m.id, vols), s ++ sales}

          {"building", _, acct} when not is_nil(acct) ->
            {Map.put(flows, m.id, building_use(acct, hours)), sales}

          _ ->
            {flows, sales}
        end
      end)

    # Station inlets get what their taps and buildings used plus a little loss;
    # the borehole pumps the main station's sales plus both inlets plus loss.
    station_draw = fn sid ->
      meters
      |> Enum.filter(&(&1.station_id == sid and &1.kind in ~w(sales_point building)))
      |> Enum.map(&flows[&1.id])
      |> sum_series(length(hours))
    end

    inlets =
      for m <- meters, m.kind == "inlet", into: %{} do
        {m.id, Enum.map(station_draw.(m.station_id), &(&1 * (1.02 + :rand.uniform() * 0.02)))}
      end

    flows = Map.merge(flows, inlets)

    flows =
      for m <- meters, m.kind == "borehole", into: flows do
        own = station_draw.(main.id)
        all = sum_series([own | Map.values(inlets)], length(hours))
        {m.id, Enum.map(all, &(&1 * (1.03 + :rand.uniform() * 0.03)))}
      end

    finals = insert_readings(meters, flows, hours)
    sales |> Enum.chunk_every(2_000) |> Enum.each(&Repo.insert_all(Sale, &1))

    for m <- meters do
      m
      |> Ecto.Changeset.change(
        install_date: DateTime.to_date(start),
        last_reading_l: finals[m.id],
        last_reading_at: now
      )
      |> Repo.update!()
    end

    for {_, s} <- stations, do: s |> Ecto.Changeset.change(last_seen_at: DateTime.utc_now(:second)) |> Repo.update!()

    buildings(accounts, finals, now)
    alerts(meters, accounts)
    users = users(stations, accounts)

    %{readings: map_size(finals) * length(hours), sales: length(sales), logins: users}
  end

  ## Taps and trucks

  # Kenya local hour of a UTC time.
  defp local_hour(t), do: rem(t.hour + 3, 24)

  defp busy(h) when h in 6..8, do: 0.8
  defp busy(h) when h in 9..15, do: 0.6
  defp busy(h) when h in 16..18, do: 1.0
  defp busy(h) when h == 19, do: 0.4
  defp busy(_), do: 0.0

  defp sales_for(sp, station, hours, tariff) do
    peak = %{"main" => 14, "supplied" => 9}[station.kind] * if(station.code == "station-b", do: 0.7, else: 1)

    hours
    |> Enum.map(fn t ->
      sales =
        case sp.kind do
          "jerrican" ->
            for _ <- 1..max(round(peak * busy(local_hour(t)) * (0.6 + :rand.uniform() * 0.8)), 0)//1 do
              sale(sp, t, 20 * Enum.random([1, 1, 2, 2, 3, 4, 5]), tariff)
            end

          "truck" ->
            chance = if station.kind == "main", do: 0.22, else: 0.09
            if busy(local_hour(t)) > 0 and :rand.uniform() < chance,
              do: [sale(sp, t, Enum.random([5_000, 10_000, 10_000]), tariff)],
              else: []
        end

      {Enum.reduce(sales, 0, &(&1.litres_dispensed |> Decimal.to_float() |> Kernel.+(&2))), sales}
    end)
    |> Enum.unzip()
    |> then(fn {vols, sales} -> {vols, List.flatten(sales)} end)
  end

  defp sale(sp, hour_end, litres, tariff) do
    at = DateTime.add(hour_end, -:rand.uniform(3599))
    cash? = :rand.uniform() < 0.15
    litres = Decimal.new(litres)

    %{
      id: Ecto.UUID.generate(),
      sales_point_id: sp.id,
      station_id: sp.station_id,
      kind: sp.kind,
      litres_paid: litres,
      litres_dispensed: litres,
      amount: Billing.price_for_litres(tariff, litres),
      method: if(cash?, do: "cash", else: "mpesa_stk"),
      mpesa_code: if(cash?, do: nil, else: code()),
      status: "completed",
      completed_at: DateTime.add(at, 120),
      inserted_at: at,
      updated_at: at
    }
  end

  ## Buildings

  defp building_use(acct, hours) do
    base = if acct.billing_mode == "postpaid", do: 110, else: 70

    Enum.map(hours, fn t ->
      factor =
        case local_hour(t) do
          h when h in 0..4 -> 0.06
          h when h in 5..8 -> 1.6
          h when h in 9..16 -> 0.7
          h when h in 17..21 -> 1.4
          _ -> 0.4
        end

      base * factor * (0.7 + :rand.uniform() * 0.6)
    end)
  end

  defp insert_readings(meters, flows, hours) do
    Enum.reduce(meters, %{}, fn m, finals ->
      case flows[m.id] do
        nil ->
          finals

        vols ->
          opening = start_reading(m.kind)

          {rows, last} =
            Enum.zip(hours, vols)
            |> Enum.map_reduce(opening, fn {t, v}, acc ->
              acc = acc + v
              {%{meter_id: m.id, time: t, cumulative_l: dec(acc), flow_lpm: dec(v / 60), source: "device"}, acc}
            end)

          rows |> Enum.chunk_every(2_000) |> Enum.each(&Repo.insert_all(Reading, &1))
          m |> Ecto.Changeset.change(start_reading_l: dec(opening)) |> Repo.update!()
          Map.put(finals, m.id, dec(last))
      end
    end)
  end

  defp start_reading("borehole"), do: 2_480_000.0
  defp start_reading("inlet"), do: 640_000.0 + :rand.uniform(200_000)
  defp start_reading(_), do: 15_000.0 + :rand.uniform(60_000)

  # Last month's bills for postpaid buildings (one paid, one still owing),
  # M-Pesa top-ups for prepaid ones, and one payment with a mistyped account.
  defp buildings(accounts, finals, now) do
    {y, m, _} = Date.to_erl(Settings.local_today())
    this_month = Date.new!(y, m, 1)
    last_month = Date.add(this_month, -1) |> Date.beginning_of_month()

    accounts
    |> Map.values()
    |> Enum.sort_by(& &1.account_number)
    |> Enum.with_index()
    |> Enum.each(fn {acct, i} ->
      case acct.billing_mode do
        "postpaid" ->
          opening = Tiriko.Metering.register_at(acct.meter_id, Settings.local_midnight_utc(last_month))
          acct = acct |> Ecto.Changeset.change(last_billed_reading_l: opening) |> Repo.update!()
          cutoff = Settings.local_midnight_utc(this_month)
          {:ok, bill} = Billing.create_bill(acct, last_month, Date.end_of_month(last_month), cutoff)

          if rem(i, 2) == 1 do
            pay(acct, bill.amount, DateTime.add(cutoff, 30 * 3600))
            Billing.allocate(acct, bill.amount)
          end

        "prepaid" ->
          tariff = Billing.current_tariff("building", acct.station_id)
          used = Decimal.sub(finals[acct.meter_id], Decimal.new(round(start_of(acct.meter_id))))
          cost = used |> Decimal.mult(Billing.Tariff.price_per_litre(tariff)) |> Decimal.to_float()
          # The seed's opening credit (KES 2,000) plus top-ups, leaving ~1,200.
          top_up = Float.ceil((cost - 2_000 + 1_200) / 4 / 500) * 500

          for k <- 0..3 do
            pay(acct, Decimal.new(round(top_up)), DateTime.add(now, -(@days - 2 - k * 9) * 86_400 + :rand.uniform(36_000)))
          end

          credit = Decimal.from_float(2_000 + top_up * 4 - cost) |> Decimal.round(2)

          acct
          |> Ecto.Changeset.change(credit_balance: credit, last_charged_reading_l: finals[acct.meter_id])
          |> Repo.update!()
      end
    end)

    %Payment{}
    |> Payment.changeset(%{
      method: "mpesa_c2b", amount: 1_500, status: "unmatched", mpesa_code: code(),
      payer_name: "Demo payer", account_ref: "A1OO1", received_at: DateTime.add(now, -20 * 3600)
    })
    |> Repo.insert!()
  end

  defp start_of(meter_id), do: Repo.get!(Meter, meter_id).start_reading_l |> Decimal.to_float()

  defp pay(acct, amount, at) do
    %Payment{}
    |> Payment.changeset(%{
      method: "mpesa_c2b", amount: amount, status: "matched", mpesa_code: code(),
      payer_name: acct.contact_person, account_ref: acct.account_number,
      received_at: at, building_account_id: acct.id
    })
    |> Repo.insert!()
  end

  defp alerts(meters, accounts) do
    b1 = Enum.find(meters, &(&1.kind == "building" and accounts[&1.id] && accounts[&1.id].account_number == "B1001"))
    a_inlet = Enum.find(meters, &(&1.kind == "inlet"))

    if b1,
      do: Alerts.raise_alert(:night_flow, meter: b1, message: "Building B1: water flowing between midnight and 4 am (possible leak).")

    if a_inlet,
      do: Alerts.raise_alert(:loss_spike, station_id: a_inlet.station_id, severity: "info",
        message: "Demo: losses at this station were 4% yesterday.")
  end

  ## Logins

  defp users(stations, accounts) do
    station_a = Enum.find(Map.values(stations), &(&1.code == "station-a"))
    a1 = Enum.find(Map.values(accounts), &(&1.account_number == "A1001"))

    for {role, email, extra} <- [
          {"owner", "demo-owner@tiriko.goramaber.com", %{}},
          {"attendant", "demo-attendant@tiriko.goramaber.com", %{"station_id" => station_a && station_a.id}},
          {"customer", "demo-customer@tiriko.goramaber.com", %{"building_account_id" => a1 && a1.id}}
        ] do
      password = :crypto.strong_rand_bytes(9) |> Base.url_encode64()

      {:ok, _} =
        Accounts.create_user(nil, Map.merge(%{"name" => "Demo #{role}", "email" => email, "password" => password, "role" => role}, extra))

      {role, email, password}
    end
  end

  ## Helpers

  defp sum_series(series, n), do: Enum.reduce(series, List.duplicate(0.0, n), &Enum.zip_with(&1, &2, fn a, b -> a + b end))

  defp dec(f), do: (f * 1.0) |> Decimal.from_float() |> Decimal.round(3)

  defp code do
    "DEMO" <> (for _ <- 1..6, into: "", do: <<Enum.random(~c"ABCDEFGHJKLMNPQRSTUVWXYZ23456789")>>)
  end
end
