defmodule TirikoWeb.UserSocket do
  use Phoenix.Socket

  channel "live", TirikoWeb.LiveChannel

  @impl true
  def connect(%{"token" => token}, socket, _info) do
    case Tiriko.Accounts.ApiAuth.verify_access(token) do
      {:ok, user} -> {:ok, assign(socket, :user, user)}
      _ -> :error
    end
  end

  def connect(_, _, _), do: :error

  @impl true
  def id(socket), do: "user_socket:#{socket.assigns.user.id}"
end
