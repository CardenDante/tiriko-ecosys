defmodule Tiriko.Alerts.Alert do
  use Tiriko.Schema

  @kinds ~w(no_borehole_flow night_flow controller_offline valve_failed meter_tamper loss_spike unmatched_payment)

  schema "alerts" do
    field :kind, :string
    field :severity, :string, default: "warning"
    field :message, :string
    field :status, :string, default: "open"
    field :dedupe_key, :string
    field :handled_at, :utc_datetime
    belongs_to :station, Tiriko.Network.Station
    belongs_to :meter, Tiriko.Network.Meter
    belongs_to :handled_by, Tiriko.Accounts.User
    timestamps()
  end

  def kinds, do: @kinds
end
