defmodule Tiriko.Billing.Bill do
  use Tiriko.Schema

  schema "bills" do
    field :number, :string
    field :period_start, :date
    field :period_end, :date
    field :opening_reading_l, :decimal
    field :closing_reading_l, :decimal
    field :volume_l, :decimal
    field :unit_price, :decimal
    field :water_charge, :decimal
    field :fixed_charge, :decimal, default: Decimal.new(0)
    field :penalty, :decimal, default: Decimal.new(0)
    field :amount, :decimal
    field :paid_amount, :decimal, default: Decimal.new(0)
    field :status, :string, default: "unpaid"
    field :due_date, :date
    field :sent_at, :utc_datetime
    belongs_to :building_account, Tiriko.Network.BuildingAccount
    timestamps()
  end

  def balance(%__MODULE__{amount: a, paid_amount: p}), do: Decimal.sub(a, p)
end
