defmodule Tiriko.Messaging do
  @moduledoc """
  Outgoing SMS (and later WhatsApp). Every message is saved in `messages` and
  sent by an Oban job, so a provider outage only delays it (retries).

  The provider is set by `config :tiriko, :sms_adapter` —
  `Tiriko.Messaging.AfricasTalking` in production, `Tiriko.Messaging.LogAdapter`
  in dev/test.
  """
  import Ecto.Query
  alias Tiriko.Repo
  alias Tiriko.Messaging.Message

  def send_sms(to, body, opts \\ []) do
    {:ok, msg} =
      %Message{
        channel: "sms",
        to: Tiriko.Phone.normalize(to),
        body: body,
        purpose: opts[:purpose],
        building_account_id: opts[:building_account_id]
      }
      |> Repo.insert()

    %{message_id: msg.id} |> Tiriko.Workers.SendMessage.new() |> Oban.insert!()
    {:ok, msg}
  end

  def deliver(%Message{status: "sent"} = msg), do: {:ok, msg}

  def deliver(%Message{} = msg) do
    adapter = Application.get_env(:tiriko, :sms_adapter, Tiriko.Messaging.LogAdapter)

    case adapter.send_sms("+" <> msg.to, msg.body) do
      {:ok, ref} ->
        msg |> Ecto.Changeset.change(status: "sent", provider_ref: ref, error: nil) |> Repo.update()

      {:error, reason} ->
        msg |> Ecto.Changeset.change(status: "failed", error: inspect(reason) |> String.slice(0, 250)) |> Repo.update()
        {:error, reason}
    end
  end

  def list_messages(opts \\ []) do
    q = from m in Message, order_by: [desc: m.inserted_at], limit: ^Keyword.get(opts, :limit, 100)
    q = if a = opts[:account_id], do: where(q, [m], m.building_account_id == ^a), else: q
    Repo.all(q)
  end
end
