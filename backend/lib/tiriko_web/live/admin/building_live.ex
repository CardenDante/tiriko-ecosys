defmodule TirikoWeb.Admin.BuildingLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers
  alias Tiriko.{Network, Billing, Payments}
  alias Tiriko.Network.BuildingAccount

  @impl true
  def mount(_p, _s, socket) do
    {:ok,
     assign(socket, page_title: "Buildings", station_options: options(Network.list_stations()),
       meter_options: options(Network.list_meters(kind: "building"), &"#{&1.name} (#{&1.station.name})"),
       cash_for: nil)}
  end

  @impl true
  def handle_params(params, _url, socket) do
    accts = Network.list_building_accounts()
    socket = assign(socket, accounts: accts, balances: Map.new(accts, &{&1.id, Billing.account_balance(&1)}))

    socket =
      case socket.assigns.live_action do
        :new -> assign(socket, b: %BuildingAccount{}, form: to_form(Network.change_building_account(%BuildingAccount{})))
        :edit ->
          b = Network.get_building_account!(params["id"])
          assign(socket, b: b, form: to_form(Network.change_building_account(b)))
        :index -> socket
      end

    {:noreply, socket}
  end

  @impl true
  def handle_event("save", %{"building_account" => p}, socket) do
    result =
      if socket.assigns.b.id,
        do: Network.update_building_account(socket.assigns.actor, socket.assigns.b, p),
        else: Network.create_building_account(socket.assigns.actor, p)

    case result do
      {:ok, _} -> {:noreply, socket |> put_flash(:info, "Building saved") |> push_patch(to: ~p"/admin/buildings")}
      {:error, cs} -> {:noreply, assign(socket, :form, to_form(cs))}
    end
  end

  def handle_event("cash-open", %{"id" => id}, socket), do: {:noreply, assign(socket, :cash_for, id)}
  def handle_event("cash-cancel", _, socket), do: {:noreply, assign(socket, :cash_for, nil)}

  def handle_event("cash", %{"amount" => amount, "note" => note}, socket) do
    b = Network.get_building_account!(socket.assigns.cash_for)

    case Payments.record_cash(socket.assigns.actor, b, amount, note) do
      {:ok, _} ->
        {:noreply, socket |> assign(:cash_for, nil) |> put_flash(:info, "Cash payment recorded for #{b.name}") |> push_patch(to: ~p"/admin/buildings")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Enter a valid amount")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header title="Buildings">
      Buildings connected to a station. The account number is what the customer enters as the M-Pesa Paybill account.
      <:actions><.button patch={~p"/admin/buildings/new"} variant="primary">Add building</.button></:actions>
    </.page_header>

    <.form_panel :if={@live_action in [:new, :edit]} title={if @b.id, do: "Edit building", else: "New building"} back={~p"/admin/buildings"}>
      <.form for={@form} phx-submit="save">
        <div class="grid grid-cols-2 gap-x-4">
          <.input field={@form[:name]} label="Building name" />
          <.input field={@form[:account_number]} label="Account number (Paybill)" />
          <.input field={@form[:contact_person]} label="Contact person" />
          <.input field={@form[:phone]} label="Phone (for bills and receipts)" />
          <.input field={@form[:station_id]} type="select" label="Station" prompt="Choose…" options={@station_options} />
          <.input field={@form[:meter_id]} type="select" label="Meter + valve" prompt="Choose…" options={@meter_options} />
          <.input field={@form[:billing_mode]} type="select" label="Billing" options={[{"Monthly bill (postpaid)", "postpaid"}, {"Prepaid credit", "prepaid"}]} />
          <div class="pt-6">
            <.input field={@form[:auto_shutoff]} type="checkbox" label="Close supply automatically (unpaid / no credit)" />
            <.input field={@form[:active]} type="checkbox" label="Active" />
          </div>
        </div>
        <.button variant="primary">Save</.button>
      </.form>
    </.form_panel>

    <div :if={@cash_for} class="bg-white rounded-lg border border-base-300 p-6 mb-6 max-w-md">
      <h2 class="font-semibold mb-3">Record cash payment</h2>
      <form phx-submit="cash" class="space-y-3">
        <input name="amount" type="number" min="1" step="1" placeholder="Amount (KES)" class="input w-full" required />
        <input name="note" placeholder="Note (optional)" class="input w-full" />
        <div class="flex gap-2">
          <button class="btn btn-primary">Save</button>
          <button type="button" class="btn" phx-click="cash-cancel">Cancel</button>
        </div>
      </form>
    </div>

    <.table id="buildings" rows={@accounts}>
      <:col :let={b} label="Building">{b.name}<div class="text-xs opacity-60">{b.contact_person} {b.phone}</div></:col>
      <:col :let={b} label="Account">{b.account_number}</:col>
      <:col :let={b} label="Station">{b.station.name}</:col>
      <:col :let={b} label="Billing">{b.billing_mode}{if !b.auto_shutoff, do: " · never auto-close"}</:col>
      <:col :let={b} label="Supply"><.badge status={b.supply_state} /></:col>
      <:col :let={b} label="Owes / credit">
        {if b.billing_mode == "prepaid", do: kes(b.credit_balance) <> " credit", else: kes(@balances[b.id])}
      </:col>
      <:action :let={b}>
        <.link patch={~p"/admin/buildings/#{b.id}/edit"}>Edit</.link>
        <a href="#" phx-click="cash-open" phx-value-id={b.id} class="ml-3">Cash</a>
      </:action>
    </.table>
    """
  end
end
