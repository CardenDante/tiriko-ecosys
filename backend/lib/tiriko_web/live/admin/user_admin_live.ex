defmodule TirikoWeb.Admin.UserAdminLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers
  alias Tiriko.{Accounts, Network}
  alias Tiriko.Accounts.User

  @impl true
  def mount(_p, _s, socket) do
    {:ok,
     assign(socket, page_title: "Users", station_options: options(Network.list_stations()),
       building_options: options(Network.list_building_accounts(), &"#{&1.name} (#{&1.account_number})"))}
  end

  @impl true
  def handle_params(params, _, socket) do
    socket = assign(socket, :users, Accounts.list_users())

    socket =
      case socket.assigns.live_action do
        :new -> assign(socket, user: %User{}, form: to_form(Accounts.change_user_admin(%User{role: "attendant"})))
        :edit ->
          u = Accounts.get_user!(params["id"])
          assign(socket, user: u, form: to_form(Accounts.change_user_admin(u)))
        :index -> socket
      end

    {:noreply, socket}
  end

  @impl true
  def handle_event("save", %{"user" => p}, socket) do
    actor = socket.assigns.actor

    cond do
      actor.role != "admin" and p["role"] == "admin" ->
        {:noreply, put_flash(socket, :error, "Only an admin can create admins")}

      true ->
        result =
          if socket.assigns.user.id,
            do: Accounts.update_user(actor, socket.assigns.user, p),
            else: Accounts.create_user(actor, p)

        case result do
          {:ok, _} -> {:noreply, socket |> put_flash(:info, "User saved") |> push_patch(to: ~p"/admin/users")}
          {:error, cs} -> {:noreply, assign(socket, :form, to_form(cs))}
        end
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header title="Users">
      Owner and attendants use the mobile app; building customers may get an optional login.
      <:actions><.button patch={~p"/admin/users/new"} variant="primary">Add user</.button></:actions>
    </.page_header>

    <.form_panel :if={@live_action in [:new, :edit]} title={if @user.id, do: "Edit user", else: "New user"} back={~p"/admin/users"}>
      <.form for={@form} phx-submit="save">
        <div class="grid grid-cols-2 gap-x-4">
          <.input field={@form[:name]} label="Name" />
          <.input field={@form[:role]} type="select" label="Role" options={[{"Owner", "owner"}, {"Station attendant", "attendant"}, {"Building customer", "customer"}, {"Admin", "admin"}]} />
          <.input field={@form[:phone]} label="Phone (app login)" />
          <.input field={@form[:email]} type="email" label="Email (web login)" />
          <.input field={@form[:station_id]} type="select" label="Station (attendants)" prompt="—" options={@station_options} />
          <.input field={@form[:building_account_id]} type="select" label="Building (customers)" prompt="—" options={@building_options} />
          <.input field={@form[:password]} type="password" label={if @user.id, do: "New password (leave empty to keep)", else: "Password (12+ characters)"} value="" />
          <div class="pt-6"><.input field={@form[:active]} type="checkbox" label="Active" /></div>
        </div>
        <.button variant="primary">Save</.button>
      </.form>
    </.form_panel>

    <.table id="users" rows={@users}>
      <:col :let={u} label="Name">{u.name}</:col>
      <:col :let={u} label="Role">{u.role}</:col>
      <:col :let={u} label="Login">{u.phone}<div class="text-xs opacity-60">{u.email}</div></:col>
      <:col :let={u} label="Station / building">{(u.station && u.station.name) || (u.building_account && u.building_account.name) || "—"}</:col>
      <:col :let={u} label="Active">{if u.active, do: "Yes", else: "No"}</:col>
      <:action :let={u}><.link patch={~p"/admin/users/#{u.id}/edit"}>Edit</.link></:action>
    </.table>
    """
  end
end
