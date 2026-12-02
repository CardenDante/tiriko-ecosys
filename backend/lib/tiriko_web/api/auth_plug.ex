defmodule TirikoWeb.API.AuthPlug do
  @moduledoc "Bearer-token auth for /api, plus role checks."
  import Plug.Conn
  import Phoenix.Controller, only: [json: 2]

  def init(opts), do: opts

  def call(conn, _opts) do
    with ["Bearer " <> token] <- get_req_header(conn, "authorization"),
         {:ok, user} <- Tiriko.Accounts.ApiAuth.verify_access(token) do
      assign(conn, :current_user, user)
    else
      _ -> conn |> put_status(401) |> json(%{error: "unauthorized"}) |> halt()
    end
  end

  @doc "Plug: `plug :require_role, ~w(owner admin)`"
  def require_role(conn, roles) do
    if conn.assigns.current_user.role in roles,
      do: conn,
      else: conn |> put_status(403) |> json(%{error: "forbidden"}) |> halt()
  end
end
