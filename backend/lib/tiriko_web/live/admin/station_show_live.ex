defmodule TirikoWeb.Admin.StationShowLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers
  alias Tiriko.{Network, Devices, Settings, WaterBalance, Billing}

  @impl true
  def mount(%{"id" => id}, _s, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Tiriko.PubSub, "station:#{id}")
    {:ok, socket |> assign(:id, id) |> load()}
  end

  defp load(socket) do
    s = Network.get_station_full!(socket.assigns.id)
    today = Settings.local_today()
    bal = WaterBalance.compute(Settings.local_midnight_utc(today), DateTime.utc_now(:second)).stations[s.id]

    assign(socket, station: s, bal: bal, page_title: s.name,
      balances: Map.new(s.building_accounts, &{&1.id, Billing.account_balance(&1)}),
      actions: Devices.list_valve_actions(limit: 15) |> Enum.filter(&(&1.station_id == s.id)))
  end

  @impl true
  def handle_info({:station_update, _}, socket), do: {:noreply, load(socket)}
  def handle_info(_, socket), do: {:noreply, socket}

  @impl true
  def handle_event("valve", %{"meter" => mid, "action" => action}, socket) do
    meter = Network.get_meter!(mid)
    reason = "manual #{action} from back office by #{socket.assigns.actor.name || socket.assigns.actor.email}"

    result =
      case Enum.find(socket.assigns.station.building_accounts, &(&1.meter_id == mid)) do
        nil -> Devices.send_valve_command(socket.assigns.actor, meter, action, reason)
        b -> Devices.set_supply(socket.assigns.actor, b, action, reason)
      end

    socket =
      case result do
        {:ok, _} -> put_flash(socket, :info, "#{String.capitalize(action)} command sent to #{meter.name}. Waiting for the controller to confirm.")
        {:error, e} -> put_flash(socket, :error, "Could not send: #{inspect(e)}")
      end

    {:noreply, load(socket)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header title={@station.name}>
      {if @station.kind == "main", do: "Main station: borehole and main tanks", else: "Supplied from the main tanks"}
      · controller {@station.controller_id || "not set"} · last seen {dt(@station.last_seen_at)}
      <:actions>
        <.button patch={~p"/admin/stations/#{@station.id}/edit"}>Edit</.button>
      </:actions>
    </.page_header>

    <div :if={@bal} class="grid grid-cols-2 lg:grid-cols-5 gap-4 mb-6">
      <.stat label={if @station.kind == "main", do: "Pumped today", else: "Received today"} value={litres(@bal.inflow_l)} />
      <.stat label="Jerricans" value={litres(@bal.jerrican_l)} />
      <.stat label="Trucks" value={litres(@bal.truck_l)} />
      <.stat label="Buildings" value={litres(@bal.building_l)} />
      <.stat label="Losses" value={pct(@bal.loss_pct)} hint={litres(@bal.loss_l)} />
    </div>

    <h2 class="font-semibold text-secondary mb-3">Meters and valves</h2>
    <.table id="meters" rows={@station.meters}>
      <:col :let={m} label="Meter">{m.name}<div class="text-xs opacity-60">{m.serial} · ch {m.channel}</div></:col>
      <:col :let={m} label="Kind">{m.kind}</:col>
      <:col :let={m} label="Register">{litres(m.last_reading_l)}</:col>
      <:col :let={m} label="Last reading">{dt(m.last_reading_at)}</:col>
      <:col :let={m} label="Valve">
        <span :if={m.has_valve}><.badge status={m.valve_state} /></span>
        <span :if={!m.has_valve} class="opacity-50">no valve</span>
      </:col>
      <:action :let={m}>
        <span :if={m.has_valve} class="flex gap-2">
          <button class="btn btn-xs" phx-click="valve" phx-value-meter={m.id} phx-value-action="open"
            data-confirm={"Open the valve on #{m.name}?"}>Open</button>
          <button class="btn btn-xs btn-error btn-soft" phx-click="valve" phx-value-meter={m.id} phx-value-action="close"
            data-confirm={"Close the valve on #{m.name}?"}>Close</button>
        </span>
      </:action>
    </.table>

    <div class="grid lg:grid-cols-2 gap-6 mt-8">
      <div>
        <h2 class="font-semibold text-secondary mb-3">Sales points</h2>
        <.table id="sps" rows={@station.sales_points}>
          <:col :let={sp} label="Name">{sp.name}</:col>
          <:col :let={sp} label="Type">{sp.kind}</:col>
          <:col :let={sp} label="Meter">{sp.meter.name}</:col>
        </.table>
      </div>
      <div>
        <h2 class="font-semibold text-secondary mb-3">Buildings</h2>
        <.table id="bld" rows={@station.building_accounts}>
          <:col :let={b} label="Building">{b.name}<div class="text-xs opacity-60">{b.account_number} · {b.billing_mode}</div></:col>
          <:col :let={b} label="Supply"><.badge status={b.supply_state} /></:col>
          <:col :let={b} label={"Balance / credit"}>
            {if b.billing_mode == "prepaid", do: kes(b.credit_balance) <> " credit", else: kes(@balances[b.id])}
          </:col>
        </.table>
      </div>
    </div>

    <h2 class="font-semibold text-secondary mt-8 mb-3">Recent valve actions</h2>
    <.table id="va" rows={@actions}>
      <:col :let={v} label="When">{dt(v.inserted_at)}</:col>
      <:col :let={v} label="Meter">{v.meter.name}</:col>
      <:col :let={v} label="Action">{v.action}{if v.litres, do: " (#{v.litres} L)"}</:col>
      <:col :let={v} label="Reason">{v.reason}</:col>
      <:col :let={v} label="By">{(v.requested_by && v.requested_by.name) || "automatic"}</:col>
      <:col :let={v} label="Status"><.badge status={v.status} /></:col>
    </.table>
    """
  end
end
