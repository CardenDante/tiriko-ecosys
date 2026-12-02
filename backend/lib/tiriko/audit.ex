defmodule Tiriko.Audit do
  @moduledoc "Full log of who did what — especially valve actions and price changes."
  import Ecto.Query
  alias Tiriko.Repo
  alias Tiriko.Audit.Log

  def log(actor, action, entity \\ nil, data \\ %{}) do
    {entity_name, entity_id} =
      case entity do
        %{__struct__: mod, id: id} -> {mod |> Module.split() |> List.last(), id}
        nil -> {nil, nil}
      end

    %Log{
      actor_id: actor_id(actor),
      action: to_string(action),
      entity: entity_name,
      entity_id: entity_id,
      data: data
    }
    |> Repo.insert!()
  end

  def list(opts \\ []) do
    limit = Keyword.get(opts, :limit, 200)

    from(l in Log, order_by: [desc: l.inserted_at], limit: ^limit, preload: :actor)
    |> Repo.all()
  end

  defp actor_id(%{id: id}), do: id
  defp actor_id(%{user: %{id: id}}), do: id
  defp actor_id(_), do: nil
end
