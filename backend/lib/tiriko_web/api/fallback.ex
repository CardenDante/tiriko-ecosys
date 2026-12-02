defmodule TirikoWeb.API.Fallback do
  use TirikoWeb, :controller
  alias TirikoWeb.API.Serializer, as: S

  def call(conn, {:error, %Ecto.Changeset{} = cs}), do: conn |> put_status(422) |> json(%{errors: S.errors(cs)})
  def call(conn, {:error, :forbidden}), do: conn |> put_status(403) |> json(%{error: "forbidden"})
  def call(conn, {:error, :not_found}), do: conn |> put_status(404) |> json(%{error: "not_found"})
  def call(conn, {:error, reason}), do: conn |> put_status(422) |> json(%{error: inspect(reason)})
end
