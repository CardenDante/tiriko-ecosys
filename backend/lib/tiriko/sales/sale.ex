defmodule Tiriko.Sales.Sale do
  @moduledoc """
  A jerrican or truck sale. Pay-then-dispense lifecycle:
  pending_payment -> dispensing -> completed  (or failed / cancelled).
  """
  use Tiriko.Schema

  schema "sales" do
    field :kind, :string
    field :litres_paid, :decimal
    field :litres_dispensed, :decimal
    field :amount, :decimal
    field :method, :string
    field :phone, :string
    field :mpesa_code, :string
    field :checkout_request_id, :string
    field :status, :string, default: "pending_payment"
    field :start_reading_l, :decimal
    field :completed_at, :utc_datetime
    belongs_to :sales_point, Tiriko.Network.SalesPoint
    belongs_to :station, Tiriko.Network.Station
    belongs_to :attendant, Tiriko.Accounts.User
    timestamps()
  end
end
