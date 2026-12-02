defmodule Tiriko.Network.Station do
  @moduledoc """
  A site with one UC300 controller. `main` is the borehole station that fills
  the main tanks; `supplied` stations receive water from the main tanks.
  """
  use Tiriko.Schema

  @kinds ~w(main supplied)

  schema "stations" do
    field :name, :string
    field :code, :string
    field :kind, :string
    field :location, :string
    field :controller_id, :string
    field :last_seen_at, :utc_datetime
    field :active, :boolean, default: true
    belongs_to :inlet_meter, Tiriko.Network.Meter
    has_many :meters, Tiriko.Network.Meter
    has_many :sales_points, Tiriko.Network.SalesPoint
    has_many :building_accounts, Tiriko.Network.BuildingAccount
    timestamps()
  end

  def kinds, do: @kinds

  def changeset(station, attrs) do
    station
    |> cast(attrs, [:name, :code, :kind, :location, :controller_id, :active, :inlet_meter_id])
    |> validate_required([:name, :code, :kind])
    |> update_change(:code, &String.downcase/1)
    |> validate_format(:code, ~r/^[a-z0-9_-]+$/, message: "letters, digits, - and _ only")
    |> validate_inclusion(:kind, @kinds)
    |> unique_constraint(:code)
    |> unique_constraint(:controller_id)
  end
end
