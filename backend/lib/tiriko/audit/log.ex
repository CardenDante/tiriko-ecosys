defmodule Tiriko.Audit.Log do
  use Tiriko.Schema

  schema "audit_logs" do
    field :action, :string
    field :entity, :string
    field :entity_id, :binary_id
    field :data, :map, default: %{}
    belongs_to :actor, Tiriko.Accounts.User
    timestamps(updated_at: false)
  end
end
