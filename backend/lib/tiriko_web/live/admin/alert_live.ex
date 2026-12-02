defmodule TirikoWeb.Admin.AlertLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers
  alias Tiriko.Alerts

  @impl true
  def mount(_p, _s, socket) do
    if connected?(socket), do: Alerts.subscribe()
    {:ok, socket |> assign(page_title: "Alerts", status: "open") |> load()}
  end

  defp load(socket) do
    status = if socket.assigns.status == "all", do: nil, else: socket.assigns.status
    assign(socket, :alerts, Alerts.list_alerts(status: status, limit: 300))
  end

  @impl true
  def handle_params(_, _, socket), do: {:noreply, socket}

  @impl true
  def handle_info({:alert, _}, socket), do: {:noreply, load(socket)}

  @impl true
  def handle_event("filter", %{"s" => s}, socket), do: {:noreply, socket |> assign(:status, s) |> load()}

  def handle_event("handle", %{"id" => id, "status" => status}, socket) do
    Alerts.handle(socket.assigns.actor, Alerts.get_alert!(id), status)
    {:noreply, load(socket)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header title="Alerts" />
    <div class="tabs tabs-box mb-4 w-fit">
      <a :for={s <- ~w(open acknowledged resolved all)} class={["tab capitalize", @status == s && "tab-active"]} phx-click="filter" phx-value-s={s}>{s}</a>
    </div>
    <.table id="alerts" rows={@alerts}>
      <:col :let={a} label="When">{dt(a.inserted_at)}</:col>
      <:col :let={a} label="Type">{Alerts.humanize(a.kind)}</:col>
      <:col :let={a} label="Station">{(a.station && a.station.name) || "—"}</:col>
      <:col :let={a} label="Message">{a.message}</:col>
      <:col :let={a} label="Severity"><.badge status={a.severity} /></:col>
      <:col :let={a} label="Status"><.badge status={a.status} /><div :if={a.handled_by} class="text-xs opacity-60">{a.handled_by.name}</div></:col>
      <:action :let={a}>
        <a :if={a.status == "open"} href="#" phx-click="handle" phx-value-id={a.id} phx-value-status="acknowledged">Acknowledge</a>
        <a :if={a.status != "resolved"} href="#" phx-click="handle" phx-value-id={a.id} phx-value-status="resolved" class="ml-3">Resolve</a>
      </:action>
    </.table>
    """
  end
end
