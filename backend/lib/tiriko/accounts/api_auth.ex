defmodule Tiriko.Accounts.ApiAuth do
  @moduledoc """
  Token login for the Flutter app.

  * access token  – signed Phoenix.Token, valid 1 hour, sent as `Authorization: Bearer`.
  * refresh token – random, stored hashed in `users_tokens` (context "api_refresh"),
                    valid 60 days, rotated on every refresh.

  The app keeps the refresh token in secure storage and unlocks it locally
  with the user's PIN or fingerprint.
  """
  import Ecto.Query
  alias Tiriko.Repo
  alias Tiriko.Accounts.{User, UserToken}

  @access_max_age 60 * 60
  @refresh_days 60
  @salt "api access"

  def login(identifier, password) when is_binary(identifier) and is_binary(password) do
    user = find_user(identifier)

    if User.valid_password?(user, password) and user.active do
      {:ok, issue(user)}
    else
      {:error, :invalid_credentials}
    end
  end

  def login(_, _), do: {:error, :invalid_credentials}

  defp find_user(identifier) do
    identifier = String.trim(identifier)

    if String.contains?(identifier, "@"),
      do: Repo.get_by(User, email: identifier),
      else: Repo.get_by(User, phone: Tiriko.Phone.normalize(identifier))
  end

  def issue(%User{} = user) do
    raw = :crypto.strong_rand_bytes(32)

    Repo.insert!(%UserToken{token: hash(raw), context: "api_refresh", user_id: user.id})

    %{
      access_token: Phoenix.Token.sign(TirikoWeb.Endpoint, @salt, user.id),
      refresh_token: Base.url_encode64(raw, padding: false),
      expires_in: @access_max_age,
      user: user
    }
  end

  def verify_access(token) do
    with {:ok, user_id} <- Phoenix.Token.verify(TirikoWeb.Endpoint, @salt, token, max_age: @access_max_age),
         %User{active: true} = user <- Repo.get(User, user_id) do
      {:ok, user}
    else
      _ -> {:error, :invalid_token}
    end
  end

  def refresh(refresh_token) do
    with {:ok, raw} <- Base.url_decode64(refresh_token || "", padding: false),
         %UserToken{} = t <- Repo.one(valid_refresh_query(hash(raw))),
         %User{active: true} = user <- Repo.get(User, t.user_id) do
      Repo.delete!(t)
      {:ok, issue(user)}
    else
      _ -> {:error, :invalid_token}
    end
  end

  def revoke(refresh_token) do
    with {:ok, raw} <- Base.url_decode64(refresh_token || "", padding: false) do
      from(t in UserToken, where: t.token == ^hash(raw) and t.context == "api_refresh") |> Repo.delete_all()
    end

    :ok
  end

  def revoke_all(%User{id: id}) do
    from(t in UserToken, where: t.user_id == ^id and t.context == "api_refresh") |> Repo.delete_all()
    :ok
  end

  defp valid_refresh_query(hashed) do
    from t in UserToken,
      where: t.token == ^hashed and t.context == "api_refresh",
      where: t.inserted_at > ago(@refresh_days, "day")
  end

  defp hash(raw), do: :crypto.hash(:sha256, raw)
end
