defmodule Tiriko.Messaging.Message do
  use Tiriko.Schema

  schema "messages" do
    field :channel, :string, default: "sms"
    field :to, :string
    field :body, :string
    field :purpose, :string
    field :status, :string, default: "queued"
    field :provider_ref, :string
    field :error, :string
    belongs_to :building_account, Tiriko.Network.BuildingAccount
    timestamps()
  end
end
