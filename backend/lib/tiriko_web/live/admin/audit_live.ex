defmodule TirikoWeb.Admin.AuditLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers

  @impl true
  def mount(_p, _s, socket), do: {:ok, assign(socket, page_title: "Audit log", logs: Tiriko.Audit.list(limit: 500))}

  @impl true
  def handle_params(_, _, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header title="Audit log">Who did what — valve actions, price changes, payments, setup.</.page_header>
    <.table id="audit" rows={@logs}>
      <:col :let={l} label="When">{dt(l.inserted_at)}</:col>
      <:col :let={l} label="Who">{(l.actor && (l.actor.name || l.actor.email)) || "system"}</:col>
      <:col :let={l} label="Action">{l.action}</:col>
      <:col :let={l} label="What">{l.entity}</:col>
      <:col :let={l} label="Details"><code class="text-xs break-all">{Jason.encode!(l.data)}</code></:col>
    </.table>
    """
  end
end
