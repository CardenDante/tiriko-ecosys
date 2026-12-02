defmodule TirikoWeb.Admin.StationLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers
  alias Tiriko.Network
  alias Tiriko.Network.Station

  @impl true
  def mount(_p, _s, socket), do: {:ok, assign(socket, :page_title, "Stations")}

  @impl true
  def handle_params(params, _url, socket) do
    socket = assign(socket, :stations, Network.list_stations())

    socket =
      case socket.assigns.live_action do
        :new -> assign(socket, station: %Station{}, form: to_form(Network.change_station(%Station{kind: "supplied"})))
        :edit ->
          s = Network.get_station!(params["id"])
          assign(socket, station: s, form: to_form(Network.change_station(s)),
            inlet_options: options(Network.list_meters(station_id: s.id), &"#{&1.name} (#{&1.kind})"))
        :index -> socket
      end

    {:noreply, socket}
  end

  @impl true
  def handle_event("validate", %{"station" => p}, socket),
    do: {:noreply, assign(socket, :form, to_form(Network.change_station(socket.assigns.station, p), action: :validate))}

  def handle_event("save", %{"station" => p}, socket) do
    result =
      if socket.assigns.station.id,
        do: Network.update_station(socket.assigns.actor, socket.assigns.station, p),
        else: Network.create_station(socket.assigns.actor, p)

    case result do
      {:ok, _} -> {:noreply, socket |> put_flash(:info, "Station saved") |> push_patch(to: ~p"/admin/stations")}
      {:error, cs} -> {:noreply, assign(socket, :form, to_form(cs))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header title="Stations">
      The main station (borehole and main tanks) and the stations it supplies.
      <:actions><.button patch={~p"/admin/stations/new"} variant="primary">Add station</.button></:actions>
    </.page_header>

    <.form_panel :if={@live_action in [:new, :edit]} title={if @station.id, do: "Edit station", else: "New station"} back={~p"/admin/stations"}>
      <.form for={@form} phx-change="validate" phx-submit="save">
        <div class="grid grid-cols-2 gap-x-4">
          <.input field={@form[:name]} label="Name" />
          <.input field={@form[:code]} label="Code (short, e.g. main, station-a)" />
          <.input field={@form[:kind]} type="select" label="Type" options={[{"Main station (borehole)", "main"}, {"Supplied station", "supplied"}]} />
          <.input field={@form[:location]} label="Location" />
          <.input field={@form[:controller_id]} label="Controller ID (UC300 serial / MQTT id)" />
          <.input :if={@station.id} field={@form[:inlet_meter_id]} type="select" label="Inlet meter" prompt="—" options={@inlet_options} />
          <.input field={@form[:active]} type="checkbox" label="Active" />
        </div>
        <.button variant="primary" phx-disable-with="Saving…">Save</.button>
      </.form>
    </.form_panel>

    <.table id="stations" rows={@stations} row_click={&JS.navigate(~p"/admin/stations/#{&1.id}")}>
      <:col :let={s} label="Name">{s.name}</:col>
      <:col :let={s} label="Code">{s.code}</:col>
      <:col :let={s} label="Type">{if s.kind == "main", do: "Main (borehole)", else: "Supplied"}</:col>
      <:col :let={s} label="Controller">{s.controller_id || "—"}</:col>
      <:col :let={s} label="Last seen">{dt(s.last_seen_at)}</:col>
      <:col :let={s} label="Active">{if s.active, do: "Yes", else: "No"}</:col>
      <:action :let={s}><.link patch={~p"/admin/stations/#{s.id}/edit"}>Edit</.link></:action>
    </.table>
    """
  end
end
