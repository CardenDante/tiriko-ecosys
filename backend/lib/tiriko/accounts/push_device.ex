defmodule Tiriko.Accounts.PushDevice do
  use Tiriko.Schema

  schema "push_devices" do
    field :token, :string
    field :platform, :string
    belongs_to :user, Tiriko.Accounts.User
    timestamps()
  end
end
