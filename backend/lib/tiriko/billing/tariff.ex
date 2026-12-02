defmodule Tiriko.Billing.Tariff do
  @moduledoc """
  Price list entry. `unit_price` is per 20 L jerrican for `jerrican`, and per
  m³ for `truck` and `building`. `fixed_charge` applies monthly to buildings.
  A nil `station_id` is the default for all stations. Takes effect from
  `effective_from`.
  """
  use Tiriko.Schema

  @kinds ~w(jerrican truck building)

  schema "tariffs" do
    field :kind, :string
    field :unit_price, :decimal
    field :fixed_charge, :decimal, default: Decimal.new(0)
    field :effective_from, :date
    belongs_to :station, Tiriko.Network.Station
    belongs_to :created_by, Tiriko.Accounts.User
    timestamps()
  end

  def kinds, do: @kinds

  def changeset(t, attrs) do
    t
    |> cast(attrs, [:station_id, :kind, :unit_price, :fixed_charge, :effective_from, :created_by_id])
    |> validate_required([:kind, :unit_price, :effective_from])
    |> validate_inclusion(:kind, @kinds)
    |> validate_number(:unit_price, greater_than: 0)
    |> validate_number(:fixed_charge, greater_than_or_equal_to: 0)
  end

  @doc "Price per litre for this tariff."
  def price_per_litre(%__MODULE__{kind: "jerrican", unit_price: p}), do: Decimal.div(p, 20)
  def price_per_litre(%__MODULE__{unit_price: p}), do: Decimal.div(p, 1000)
end
