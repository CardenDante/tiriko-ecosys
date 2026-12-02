defmodule TirikoWeb.Admin.SalesPointLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers
  alias Tiriko.Network
  alias Tiriko.Network.SalesPoint

  @impl true
  def mount(_p, _s, socket) do
    {:ok,
     assign(socket, page_title: "Sales points", station_options: options(Network.list_stations()),
       meter_options: options(Network.list_meters(kind: "sales_point"), &"#{&1.name} (#{&1.station.name})"))}
  end

  @impl true
  def handle_params(params, _url, socket) do
    socket = assign(socket, :sales_points, Network.list_sales_points())

    socket =
      case socket.assigns.live_action do
        :new -> assign(socket, sp: %SalesPoint{}, form: to_form(Network.change_sales_point(%SalesPoint{})))
        :edit ->
          sp = Network.get_sales_point!(params["id"])
          assign(socket, sp: sp, form: to_form(Network.change_sales_point(sp)))
        :index -> socket
      end

    {:noreply, socket}
  end

  @impl true
  def handle_event("save", %{"sales_point" => p}, socket) do
    result =
      if socket.assigns.sp.id,
        do: Network.update_sales_point(socket.assigns.actor, socket.assigns.sp, p),
        else: Network.create_sales_point(socket.assigns.actor, p)

    case result do
      {:ok, _} -> {:noreply, socket |> put_flash(:info, "Sales point saved") |> push_patch(to: ~p"/admin/sales-points")}
      {:error, cs} -> {:noreply, assign(socket, :form, to_form(cs))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header title="Sales points">
      Jerrican taps and truck filling points. Buyers pay by M-Pesa, then the valve dispenses the paid litres.
      <:actions><.button patch={~p"/admin/sales-points/new"} variant="primary">Add sales point</.button></:actions>
    </.page_header>

    <.form_panel :if={@live_action in [:new, :edit]} title={if @sp.id, do: "Edit sales point", else: "New sales point"} back={~p"/admin/sales-points"}>
      <.form for={@form} phx-submit="save">
        <div class="grid grid-cols-2 gap-x-4">
          <.input field={@form[:name]} label="Name" />
          <.input field={@form[:kind]} type="select" label="Type" options={[{"Jerrican tap", "jerrican"}, {"Truck filling point", "truck"}]} />
          <.input field={@form[:station_id]} type="select" label="Station" prompt="Choose…" options={@station_options} />
          <.input field={@form[:meter_id]} type="select" label="Meter + valve" prompt="Choose…" options={@meter_options} />
          <.input field={@form[:active]} type="checkbox" label="Active" />
        </div>
        <.button variant="primary">Save</.button>
      </.form>
    </.form_panel>

    <.table id="sps" rows={@sales_points}>
      <:col :let={sp} label="Name">{sp.name}</:col>
      <:col :let={sp} label="Type">{sp.kind}</:col>
      <:col :let={sp} label="Station">{sp.station.name}</:col>
      <:col :let={sp} label="Meter">{sp.meter.name}</:col>
      <:col :let={sp} label="Valve">{sp.meter.valve_state}</:col>
      <:action :let={sp}><.link patch={~p"/admin/sales-points/#{sp.id}/edit"}>Edit</.link></:action>
    </.table>
    """
  end
end
