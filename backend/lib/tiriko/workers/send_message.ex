defmodule Tiriko.Workers.SendMessage do
  use Oban.Worker, queue: :messages, max_attempts: 8

  @impl true
  def perform(%Oban.Job{args: %{"message_id" => id}}) do
    case Tiriko.Repo.get(Tiriko.Messaging.Message, id) do
      nil -> :ok
      msg ->
        case Tiriko.Messaging.deliver(msg) do
          {:ok, _} -> :ok
          {:error, reason} -> {:error, reason}
        end
    end
  end
end
