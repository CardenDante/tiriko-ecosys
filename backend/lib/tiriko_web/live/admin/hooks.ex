defmodule TirikoWeb.Admin.Hooks do
  @moduledoc "Only admin and owner may use the web back office."
  import Phoenix.LiveView

  def on_mount(:require_admin, _params, _session, socket) do
    case socket.assigns.current_scope do
      %{user: %{role: role, active: true}} when role in ~w(admin owner) ->
        {:cont, Phoenix.Component.assign(socket, :actor, socket.assigns.current_scope.user)}

      _ ->
        {:halt, socket |> put_flash(:error, "The back office is for the owner and admin.") |> redirect(to: "/users/log-in")}
    end
  end
end
