defmodule Tiriko.Network.SalesPoint do
  @moduledoc "A jerrican tap or truck filling point (pay-then-dispense)."
  use Tiriko.Schema

  @kinds ~w(jerrican truck)

  schema "sales_points" do
    field :name, :string
    field :kind, :string
    field :active, :boolean, default: true
    belongs_to :station, Tiriko.Network.Station
    belongs_to :meter, Tiriko.Network.Meter
    timestamps()
  end

  def kinds, do: @kinds

  def changeset(sp, attrs) do
    sp
    |> cast(attrs, [:station_id, :meter_id, :name, :kind, :active])
    |> validate_required([:station_id, :meter_id, :name, :kind])
    |> validate_inclusion(:kind, @kinds)
  end
end
