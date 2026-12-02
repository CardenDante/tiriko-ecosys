defmodule Tiriko.Network.Meter do
  @moduledoc """
  A water meter wired to a station's controller over RS485.

  `channel` is the key under which the controller reports this meter in its
  uplink payload. `kind`:
    * borehole    – borehole outlet (also the WRA abstraction meter)
    * inlet       – water received by a supplied station
    * sales_point – jerrican tap or truck filling point (meter + valve)
    * building    – connected building (meter + valve)
  """
  use Tiriko.Schema

  @kinds ~w(borehole inlet sales_point building)
  @valve_states ~w(open closed unknown)

  schema "meters" do
    field :name, :string
    field :serial, :string
    field :kind, :string
    field :size_dn, :integer
    field :litres_per_pulse, :decimal, default: Decimal.new(1)
    field :channel, :string
    field :has_valve, :boolean, default: false
    field :valve_state, :string, default: "unknown"
    field :install_date, :date
    field :start_reading_l, :decimal, default: Decimal.new(0)
    field :end_reading_l, :decimal
    field :removed_at, :utc_datetime
    field :last_reading_l, :decimal
    field :last_reading_at, :utc_datetime
    field :active, :boolean, default: true
    belongs_to :station, Tiriko.Network.Station
    belongs_to :replaces_meter, __MODULE__
    timestamps()
  end

  def kinds, do: @kinds

  def changeset(meter, attrs) do
    meter
    |> cast(attrs, [
      :station_id, :name, :serial, :kind, :size_dn, :litres_per_pulse, :channel,
      :has_valve, :install_date, :start_reading_l, :active, :replaces_meter_id
    ])
    |> validate_required([:station_id, :name, :serial, :kind, :channel])
    |> validate_inclusion(:kind, @kinds)
    |> validate_number(:litres_per_pulse, greater_than: 0)
    |> unique_constraint(:serial)
    |> unique_constraint([:station_id, :channel],
      name: :meters_active_channel_index,
      message: "another active meter already uses this channel"
    )
  end

  def valve_changeset(meter, state) when state in @valve_states,
    do: change(meter, valve_state: state)
end
