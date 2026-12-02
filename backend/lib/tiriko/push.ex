defmodule Tiriko.Push do
  @moduledoc """
  Push notifications to the owner's phone through Firebase Cloud Messaging.

  Phase 1: live alerts reach the open app over Phoenix Channels; this module
  records device tokens and logs. FCM HTTP v1 sending (needs a Firebase
  service account) is wired in Phase 2.
  """
  import Ecto.Query
  require Logger
  alias Tiriko.Repo
  alias Tiriko.Accounts.{PushDevice, User}

  def register_device(%User{id: uid}, token, platform) do
    now = DateTime.utc_now(:second)

    Repo.insert_all(PushDevice,
      [%{id: Ecto.UUID.generate(), user_id: uid, token: token, platform: platform, inserted_at: now, updated_at: now}],
      on_conflict: {:replace, [:user_id, :platform, :updated_at]}, conflict_target: :token)

    :ok
  end

  def notify_owners(title, body, data \\ %{}) do
    tokens =
      from(d in PushDevice, join: u in User, on: u.id == d.user_id,
        where: u.role in ["owner", "admin"] and u.active, select: d.token)
      |> Repo.all()

    Logger.info("[push x#{length(tokens)}] #{title}: #{body} #{inspect(data)}")
    :ok
  end
end
