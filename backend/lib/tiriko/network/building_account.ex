defmodule Tiriko.Network.BuildingAccount do
  @moduledoc """
  A building connected to a station. `account_number` is what the customer
  types as the M-Pesa Paybill account. Billing is `postpaid` (monthly bill) or
  `prepaid` (credit reduces as water is used).
  """
  use Tiriko.Schema

  @modes ~w(postpaid prepaid)

  schema "building_accounts" do
    field :name, :string
    field :contact_person, :string
    field :phone, :string
    field :account_number, :string
    field :billing_mode, :string, default: "postpaid"
    field :credit_balance, :decimal, default: Decimal.new(0)
    field :auto_shutoff, :boolean, default: true
    field :supply_state, :string, default: "open"
    field :last_billed_reading_l, :decimal
    field :last_billed_at, :utc_datetime
    field :last_charged_reading_l, :decimal
    field :active, :boolean, default: true
    belongs_to :station, Tiriko.Network.Station
    belongs_to :meter, Tiriko.Network.Meter
    timestamps()
  end

  def billing_modes, do: @modes

  def changeset(acct, attrs) do
    acct
    |> cast(attrs, [
      :station_id, :meter_id, :name, :contact_person, :phone, :account_number,
      :billing_mode, :auto_shutoff, :active
    ])
    |> validate_required([:station_id, :name, :account_number, :billing_mode])
    |> update_change(:account_number, &(&1 |> String.trim() |> String.upcase()))
    |> update_change(:phone, &Tiriko.Phone.normalize/1)
    |> validate_inclusion(:billing_mode, @modes)
    |> unique_constraint(:account_number)
  end
end
