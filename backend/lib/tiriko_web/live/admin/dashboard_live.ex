defmodule TirikoWeb.Admin.DashboardLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers
  alias Tiriko.{Dashboard, Alerts, Network, Payments}

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Alerts.subscribe()
      Payments.subscribe()
      for s <- Network.list_stations(), do: Phoenix.PubSub.subscribe(Tiriko.PubSub, "station:#{s.id}")
      :timer.send_interval(60_000, :refresh)
    end

    {:ok, socket |> assign(:page_title, "Dashboard") |> assign(:refresh_queued, false) |> load()}
  end

  defp load(socket) do
    assign(socket, d: Dashboard.today(), alerts: Alerts.list_alerts(status: "open", limit: 10))
  end

  @impl true
  def handle_info(:refresh, socket), do: {:noreply, socket |> assign(:refresh_queued, false) |> load()}

  def handle_info(_event, %{assigns: %{refresh_queued: true}} = socket), do: {:noreply, socket}

  def handle_info(_event, socket) do
    Process.send_after(self(), :refresh, 2_000)
    {:noreply, assign(socket, :refresh_queued, true)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header title="Today">
      {date(@d.date)} · live
    </.page_header>

    <div class="grid grid-cols-2 lg:grid-cols-4 gap-4 mb-6">
      <.stat label="Pumped from borehole" value={litres(@d.pumped_l)} />
      <.stat label="Received by stations" value={litres(@d.received_by_stations_l)} />
      <.stat label="Money collected" value={kes(@d.collected)} tone="good" />
      <.stat label="Unpaid bills" value={kes(@d.unpaid)} tone={if Decimal.gt?(@d.unpaid, 0), do: "bad", else: "default"} />
      <.stat label="Jerricans" value={litres(@d.jerrican_l)} />
      <.stat label="Trucks" value={litres(@d.truck_l)} />
      <.stat label="Buildings" value={litres(@d.building_l)} />
      <.stat
        label="Open alerts"
        value={"#{@d.open_alerts}"}
        hint={"#{@d.unmatched_payments} unmatched payments"}
        tone={if @d.open_alerts > 0, do: "bad", else: "default"}
      />
    </div>

    <div class="bg-white rounded-lg border border-base-300 mb-6 overflow-x-auto">
      <table class="table">
        <thead>
          <tr>
            <th>Station</th><th>Controller</th><th class="text-right">Water in</th><th class="text-right">Jerricans</th>
            <th class="text-right">Trucks</th><th class="text-right">Buildings</th><th class="text-right">Losses</th>
            <th class="text-right">Collected</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={s <- @d.stations} class="hover cursor-pointer" phx-click={JS.navigate(~p"/admin/stations/#{s.station.id}")}>
            <td>
              <div class="font-medium">{s.station.name}</div>
              <div class="text-xs opacity-60">{if s.station.kind == "main", do: "Main station (borehole)", else: "Supplied station"}</div>
            </td>
            <td><.badge status={if s.online, do: "online", else: "offline"} /></td>
            <td class="text-right tabular-nums">{litres(s.inflow_l)}</td>
            <td class="text-right tabular-nums">{litres(s.jerrican_l)}</td>
            <td class="text-right tabular-nums">{litres(s.truck_l)}</td>
            <td class="text-right tabular-nums">{litres(s.building_l)}</td>
            <td class={["text-right tabular-nums", s.loss_pct && Decimal.gt?(s.loss_pct, 10) && "text-error font-semibold"]}>
              {pct(s.loss_pct)}
            </td>
            <td class="text-right tabular-nums">{kes(s.collected)}</td>
          </tr>
          <tr :if={@d.stations == []}>
            <td colspan="8" class="text-center opacity-60 py-8">
              No stations yet. <.link navigate={~p"/admin/stations/new"} class="link">Add the main station</.link>.
            </td>
          </tr>
        </tbody>
      </table>
    </div>

    <h2 class="font-semibold text-secondary mb-3">Open alerts</h2>
    <div class="bg-white rounded-lg border border-base-300 divide-y divide-base-300">
      <div :for={a <- @alerts} class="px-5 py-3 flex items-center gap-4">
        <.badge status={a.severity} />
        <div class="flex-1">
          <div class="text-sm">{a.message}</div>
          <div class="text-xs opacity-60">{Alerts.humanize(a.kind)} · {dt(a.inserted_at)}</div>
        </div>
      </div>
      <div :if={@alerts == []} class="px-5 py-6 text-sm opacity-60">No open alerts.</div>
    </div>
    """
  end
end
