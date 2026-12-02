defmodule TirikoWeb.Admin.PaymentLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers
  alias Tiriko.{Payments, Network}

  @impl true
  def mount(_p, _s, socket) do
    if connected?(socket), do: Payments.subscribe()

    {:ok,
     socket
     |> assign(page_title: "Payments", building_options: options(Network.list_building_accounts(active_only: true), &"#{&1.name} (#{&1.account_number})"))
     |> load()}
  end

  defp load(socket) do
    assign(socket, unmatched: Payments.list_payments(status: "unmatched"), payments: Payments.list_payments(limit: 300))
  end

  @impl true
  def handle_params(_, _, socket), do: {:noreply, socket}

  @impl true
  def handle_info({:payment, _}, socket), do: {:noreply, load(socket)}

  @impl true
  def handle_event("assign", %{"payment_id" => pid, "building_id" => bid}, socket) when bid != "" do
    case Payments.assign(socket.assigns.actor, Payments.get_payment!(pid), Network.get_building_account!(bid)) do
      {:ok, _} -> {:noreply, socket |> put_flash(:info, "Payment assigned") |> load()}
      {:error, e} -> {:noreply, put_flash(socket, :error, "Could not assign: #{inspect(e)}")}
    end
  end

  def handle_event("assign", _, socket), do: {:noreply, put_flash(socket, :error, "Choose a building")}

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header title="Payments">
      M-Pesa Paybill payments match by account number automatically. The same M-Pesa code is never credited twice.
      <:actions><.button href={~p"/admin/exports/payments"}>Export to Excel</.button></:actions>
    </.page_header>

    <div :if={@unmatched != []} class="bg-white rounded-lg border-2 border-warning p-5 mb-6">
      <h2 class="font-semibold mb-1">To review: {length(@unmatched)} unmatched</h2>
      <p class="text-sm opacity-70 mb-3">The account number typed did not match any building. Choose the right building.</p>
      <div :for={p <- @unmatched} class="flex items-center gap-4 py-2 border-t border-base-200 text-sm">
        <div class="w-28 font-mono">{p.mpesa_code}</div>
        <div class="w-28 font-semibold">{kes(p.amount)}</div>
        <div class="flex-1">{p.payer_name} · {p.phone} · typed "<b>{p.account_ref}</b>" · {dt(p.received_at)}</div>
        <form phx-submit="assign" class="flex gap-2">
          <input type="hidden" name="payment_id" value={p.id} />
          <select name="building_id" class="select select-sm">
            <option value="">Building…</option>
            <option :for={{label, id} <- @building_options} value={id}>{label}</option>
          </select>
          <button class="btn btn-sm btn-primary">Assign</button>
        </form>
      </div>
    </div>

    <.table id="payments" rows={@payments}>
      <:col :let={p} label="When">{dt(p.received_at)}</:col>
      <:col :let={p} label="Code">{p.mpesa_code || "—"}</:col>
      <:col :let={p} label="Method">{p.method}</:col>
      <:col :let={p} label="Amount">{kes(p.amount)}</:col>
      <:col :let={p} label="From">{p.payer_name || (p.recorded_by && "cash: #{p.recorded_by.name}")}<div class="text-xs opacity-60">{p.phone}</div></:col>
      <:col :let={p} label="Building">{(p.building_account && p.building_account.name) || p.account_ref}</:col>
      <:col :let={p} label="Status"><.badge status={p.status} /></:col>
    </.table>
    """
  end
end
