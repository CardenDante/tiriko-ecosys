defmodule Tiriko.Devices.ValveAction do
  @moduledoc "Every open/close command, with why, who, and when it was confirmed."
  use Tiriko.Schema

  schema "valve_actions" do
    field :action, :string
    field :reason, :string
    field :litres, :decimal
    field :status, :string, default: "pending"
    field :attempts, :integer, default: 0
    field :sent_at, :utc_datetime
    field :confirmed_at, :utc_datetime
    belongs_to :station, Tiriko.Network.Station
    belongs_to :meter, Tiriko.Network.Meter
    belongs_to :requested_by, Tiriko.Accounts.User
    timestamps()
  end
end
