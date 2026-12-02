defmodule Tiriko.Metering.Reading do
  @moduledoc "A cumulative meter register value at a point in time (TimescaleDB hypertable)."
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key false
  @foreign_key_type :binary_id
  schema "readings" do
    field :time, :utc_datetime, primary_key: true
    field :cumulative_l, :decimal
    field :flow_lpm, :decimal
    field :source, :string, default: "device"
    field :photo_path, :string
    field :note, :string
    belongs_to :meter, Tiriko.Network.Meter, primary_key: true
    belongs_to :entered_by, Tiriko.Accounts.User
  end

  @doc "Manual entry by owner/admin: a photo and the person are required."
  def manual_changeset(reading, attrs) do
    reading
    |> cast(attrs, [:meter_id, :time, :cumulative_l, :photo_path, :note, :entered_by_id])
    |> put_change(:source, "manual")
    |> validate_required([:meter_id, :time, :cumulative_l, :entered_by_id, :photo_path])
    |> validate_number(:cumulative_l, greater_than_or_equal_to: 0)
  end
end
