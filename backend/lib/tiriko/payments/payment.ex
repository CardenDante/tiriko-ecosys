defmodule Tiriko.Payments.Payment do
  @moduledoc """
  Money received. `method`: mpesa_c2b (Paybill), mpesa_stk (STK push), cash.
  `status`: matched or unmatched (goes to the owner's review list).
  """
  use Tiriko.Schema

  schema "payments" do
    field :mpesa_code, :string
    field :method, :string
    field :amount, :decimal
    field :phone, :string
    field :payer_name, :string
    field :account_ref, :string
    field :status, :string
    field :received_at, :utc_datetime
    field :raw, :map
    belongs_to :building_account, Tiriko.Network.BuildingAccount
    belongs_to :sale, Tiriko.Sales.Sale
    belongs_to :recorded_by, Tiriko.Accounts.User
    belongs_to :matched_by, Tiriko.Accounts.User
    timestamps()
  end

  def changeset(p, attrs) do
    p
    |> cast(attrs, [
      :mpesa_code, :method, :amount, :phone, :payer_name, :account_ref, :status,
      :received_at, :raw, :building_account_id, :sale_id, :recorded_by_id, :matched_by_id
    ])
    |> validate_required([:method, :amount, :status, :received_at])
    |> validate_inclusion(:method, ~w(mpesa_c2b mpesa_stk cash))
    |> validate_inclusion(:status, ~w(matched unmatched))
    |> validate_number(:amount, greater_than: 0)
    |> unique_constraint(:mpesa_code)
  end
end
