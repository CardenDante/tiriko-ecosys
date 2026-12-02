defmodule TirikoWeb.Admin.BillLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers
  alias Tiriko.{Billing, Settings, Repo}

  @impl true
  def mount(_p, _s, socket), do: {:ok, assign(socket, page_title: "Bills", filter: "all") |> load()}

  defp load(socket) do
    assign(socket, bills: Billing.list_bills(unpaid: socket.assigns.filter == "unpaid", limit: 500),
      total_unpaid: Billing.total_unpaid())
  end

  @impl true
  def handle_params(_, _, socket), do: {:noreply, socket}

  @impl true
  def handle_event("filter", %{"f" => f}, socket), do: {:noreply, socket |> assign(:filter, f) |> load()}

  def handle_event("run", %{"month" => month}, socket) do
    with [y, m] <- String.split(month, "-"),
         {y, ""} <- Integer.parse(y), {m, ""} <- Integer.parse(m) do
      %{year: y, month: m} |> Tiriko.Workers.MonthlyBilling.new() |> Oban.insert!()
      Tiriko.Audit.log(socket.assigns.actor, "billing.run", nil, %{year: y, month: m})
      Process.send_after(self(), :reload, 3_000)
      {:noreply, put_flash(socket, :info, "Billing for #{month} started. Bills appear here in a moment; each is sent by SMS.")}
    else
      _ -> {:noreply, put_flash(socket, :error, "Choose a month")}
    end
  end

  def handle_event("send", %{"id" => id}, socket) do
    bill = Billing.get_bill!(id) |> Repo.preload(:building_account, force: true)
    Tiriko.Workers.MonthlyBilling.send_bill(bill)
    {:noreply, socket |> put_flash(:info, "Bill #{bill.number} sent") |> load()}
  end

  @impl true
  def handle_info(:reload, socket), do: {:noreply, load(socket)}

  @impl true
  def render(assigns) do
    last = Settings.local_today() |> Date.beginning_of_month() |> Date.add(-1)
    assigns = assign(assigns, :default_month, Calendar.strftime(last, "%Y-%m"))

    ~H"""
    <.page_header title="Bills">
      Monthly bills for postpaid buildings are made automatically on the 1st. Unpaid in total: <b>{kes(@total_unpaid)}</b>
      <:actions>
        <form phx-submit="run" class="flex gap-2">
          <input type="month" name="month" value={@default_month} class="input input-sm" />
          <button class="btn btn-sm btn-primary" data-confirm="Create bills for this month? Buildings already billed are skipped.">Run billing</button>
        </form>
      </:actions>
    </.page_header>

    <div class="tabs tabs-box mb-4 w-fit">
      <a class={["tab", @filter == "all" && "tab-active"]} phx-click="filter" phx-value-f="all">All</a>
      <a class={["tab", @filter == "unpaid" && "tab-active"]} phx-click="filter" phx-value-f="unpaid">Unpaid</a>
    </div>

    <.table id="bills" rows={@bills}>
      <:col :let={b} label="Bill">{b.number}</:col>
      <:col :let={b} label="Building">{b.building_account.name}<div class="text-xs opacity-60">{b.building_account.station.name}</div></:col>
      <:col :let={b} label="Period">{Calendar.strftime(b.period_start, "%b %Y")}</:col>
      <:col :let={b} label="Water">{litres(b.volume_l)}</:col>
      <:col :let={b} label="Amount">{kes(b.amount)}{if Decimal.gt?(b.penalty, 0), do: " (incl. #{kes(b.penalty)} penalty)"}</:col>
      <:col :let={b} label="Paid">{kes(b.paid_amount)}</:col>
      <:col :let={b} label="Due">{date(b.due_date)}</:col>
      <:col :let={b} label="Status"><.badge status={b.status} /></:col>
      <:action :let={b}>
        <a href="#" phx-click="send" phx-value-id={b.id}>{if b.sent_at, do: "Resend", else: "Send"}</a>
      </:action>
    </.table>
    """
  end
end
