defmodule TirikoWeb.Admin.TariffLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers
  alias Tiriko.{Billing, Network, Settings}
  alias Tiriko.Billing.Tariff

  @impl true
  def mount(_p, _s, socket) do
    {:ok,
     socket
     |> assign(page_title: "Tariffs", station_options: options(Network.list_stations()))
     |> reset()}
  end

  defp reset(socket) do
    assign(socket, tariffs: Billing.list_tariffs(),
      form: to_form(Billing.change_tariff(%Tariff{effective_from: Settings.local_today(), kind: "jerrican"})))
  end

  @impl true
  def handle_params(_, _, socket), do: {:noreply, socket}

  @impl true
  def handle_event("save", %{"tariff" => p}, socket) do
    case Billing.create_tariff(socket.assigns.actor, p) do
      {:ok, _} -> {:noreply, socket |> put_flash(:info, "Price saved") |> reset()}
      {:error, %Ecto.Changeset{} = cs} -> {:noreply, assign(socket, :form, to_form(cs))}
      {:error, :forbidden} -> {:noreply, put_flash(socket, :error, "Not allowed")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header title="Tariffs">
      Prices never change in place: add a new price with the date it takes effect. A price for a specific station beats the default.
    </.page_header>

    <div class="bg-white rounded-lg border border-base-300 p-6 mb-6 max-w-3xl">
      <h2 class="font-semibold mb-3">New price</h2>
      <.form for={@form} phx-submit="save">
        <div class="grid grid-cols-3 gap-x-4">
          <.input field={@form[:kind]} type="select" label="For" options={[{"Jerrican (per 20 L)", "jerrican"}, {"Truck (per m³)", "truck"}, {"Building (per m³)", "building"}]} />
          <.input field={@form[:station_id]} type="select" label="Station" prompt="All stations (default)" options={@station_options} />
          <.input field={@form[:effective_from]} type="date" label="Takes effect" />
          <.input field={@form[:unit_price]} type="number" step="any" label="Price (KES)" />
          <.input field={@form[:fixed_charge]} type="number" step="any" label="Monthly fixed charge (buildings)" />
        </div>
        <.button variant="primary" data-confirm="Save this price? It applies from the date chosen.">Save price</.button>
      </.form>
    </div>

    <.table id="tariffs" rows={@tariffs}>
      <:col :let={t} label="For">{t.kind}</:col>
      <:col :let={t} label="Station">{(t.station && t.station.name) || "All (default)"}</:col>
      <:col :let={t} label="Price">{kes(t.unit_price)} {if t.kind == "jerrican", do: "/ 20 L", else: "/ m³"}</:col>
      <:col :let={t} label="Fixed">{kes(t.fixed_charge)}</:col>
      <:col :let={t} label="From">{date(t.effective_from)}</:col>
      <:col :let={t} label="Set by">{(t.created_by && (t.created_by.name || t.created_by.email)) || "—"}</:col>
    </.table>
    """
  end
end
