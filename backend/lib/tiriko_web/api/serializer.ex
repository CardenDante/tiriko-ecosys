defmodule TirikoWeb.API.Serializer do
  @moduledoc "Turns structs into the JSON the Flutter app reads. Money in KES, volumes in litres."

  def num(nil), do: nil
  def num(%Decimal{} = d), do: Decimal.to_float(d)
  def num(n), do: n

  def user(u), do: %{id: u.id, name: u.name, email: u.email, phone: u.phone, role: u.role, station_id: u.station_id,
    building_account_id: u.building_account_id}

  def station(s), do: %{id: s.id, name: s.name, code: s.code, kind: s.kind, location: s.location,
    controller_id: s.controller_id, last_seen_at: s.last_seen_at}

  def meter(m), do: %{id: m.id, name: m.name, serial: m.serial, kind: m.kind, size_dn: m.size_dn, channel: m.channel,
    has_valve: m.has_valve, valve_state: m.valve_state, last_reading_l: num(m.last_reading_l),
    last_reading_at: m.last_reading_at, station_id: m.station_id}

  def sales_point(sp), do: %{id: sp.id, name: sp.name, kind: sp.kind, station_id: sp.station_id,
    meter: loaded(sp.meter, &meter/1)}

  def building(b, extra \\ %{}) do
    %{id: b.id, name: b.name, contact_person: b.contact_person, phone: b.phone, account_number: b.account_number,
      billing_mode: b.billing_mode, credit_balance: num(b.credit_balance), auto_shutoff: b.auto_shutoff,
      supply_state: b.supply_state, station_id: b.station_id, meter: loaded(b.meter, &meter/1),
      station: loaded(b.station, &station/1)}
    |> Map.merge(extra)
  end

  def tariff(t), do: %{id: t.id, kind: t.kind, unit_price: num(t.unit_price), fixed_charge: num(t.fixed_charge),
    effective_from: t.effective_from, station_id: t.station_id, station: loaded(t.station, &station/1)}

  def bill(b), do: %{id: b.id, number: b.number, period_start: b.period_start, period_end: b.period_end,
    volume_l: num(b.volume_l), opening_reading_l: num(b.opening_reading_l), closing_reading_l: num(b.closing_reading_l),
    unit_price: num(b.unit_price), water_charge: num(b.water_charge), fixed_charge: num(b.fixed_charge),
    penalty: num(b.penalty), amount: num(b.amount), paid_amount: num(b.paid_amount),
    balance: num(Decimal.sub(b.amount, b.paid_amount)), status: b.status, due_date: b.due_date, sent_at: b.sent_at,
    building: loaded(b.building_account, &%{id: &1.id, name: &1.name, account_number: &1.account_number})}

  def payment(p), do: %{id: p.id, mpesa_code: p.mpesa_code, method: p.method, amount: num(p.amount), phone: p.phone,
    payer_name: p.payer_name, account_ref: p.account_ref, status: p.status, received_at: p.received_at,
    building: loaded(p.building_account, &%{id: &1.id, name: &1.name, account_number: &1.account_number})}

  def alert(a), do: %{id: a.id, kind: a.kind, severity: a.severity, message: a.message, status: a.status,
    station: loaded(a.station, &%{id: &1.id, name: &1.name}), inserted_at: a.inserted_at, handled_at: a.handled_at,
    handled_by: loaded(a.handled_by, &%{id: &1.id, name: &1.name})}

  def valve_action(v), do: %{id: v.id, action: v.action, reason: v.reason, status: v.status, litres: num(v.litres),
    sent_at: v.sent_at, confirmed_at: v.confirmed_at, inserted_at: v.inserted_at,
    requested_by: loaded(v.requested_by, &%{id: &1.id, name: &1.name})}

  def balance(b), do: %{inflow_l: num(b.inflow_l), jerrican_l: num(b.jerrican_l), truck_l: num(b.truck_l),
    building_l: num(b.building_l), sold_l: num(b.sold_l), out_l: num(b.out_l), loss_l: num(b.loss_l),
    loss_pct: num(b.loss_pct)}

  def dashboard(d) do
    %{date: d.date, pumped_l: num(d.pumped_l), received_by_stations_l: num(d.received_by_stations_l),
      jerrican_l: num(d.jerrican_l), truck_l: num(d.truck_l), building_l: num(d.building_l),
      collected: num(d.collected), unpaid: num(d.unpaid), open_alerts: d.open_alerts,
      unmatched_payments: d.unmatched_payments,
      stations: Enum.map(d.stations, fn s ->
        s |> balance() |> Map.merge(%{station: station(s.station), collected: num(s.collected), online: s.online})
      end)}
  end

  def errors(%Ecto.Changeset{} = cs) do
    Ecto.Changeset.traverse_errors(cs, fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {k, v}, acc -> String.replace(acc, "%{#{k}}", to_string(v)) end)
    end)
  end

  defp loaded(%Ecto.Association.NotLoaded{}, _), do: nil
  defp loaded(nil, _), do: nil
  defp loaded(v, f), do: f.(v)
end
