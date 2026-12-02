defmodule TirikoWeb.API.AuthController do
  use TirikoWeb, :controller
  alias Tiriko.Accounts.ApiAuth
  alias TirikoWeb.API.Serializer, as: S

  def login(conn, %{"identifier" => id, "password" => pw}) do
    case ApiAuth.login(id, pw) do
      {:ok, tokens} -> json(conn, render_tokens(tokens))
      {:error, _} -> conn |> put_status(401) |> json(%{error: "invalid_credentials"})
    end
  end

  def refresh(conn, %{"refresh_token" => rt}) do
    case ApiAuth.refresh(rt) do
      {:ok, tokens} -> json(conn, render_tokens(tokens))
      {:error, _} -> conn |> put_status(401) |> json(%{error: "invalid_token"})
    end
  end

  def logout(conn, params) do
    ApiAuth.revoke(params["refresh_token"])
    json(conn, %{ok: true})
  end

  def me(conn, _), do: json(conn, %{user: S.user(conn.assigns.current_user)})

  def register_push(conn, %{"token" => token} = p) do
    Tiriko.Push.register_device(conn.assigns.current_user, token, p["platform"])
    json(conn, %{ok: true})
  end

  defp render_tokens(t),
    do: %{access_token: t.access_token, refresh_token: t.refresh_token, expires_in: t.expires_in, user: S.user(t.user)}
end
