defmodule Tiriko.Schema do
  @moduledoc "Common setup for Tiriko Ecto schemas (binary ids, utc timestamps)."
  defmacro __using__(_) do
    quote do
      use Ecto.Schema
      import Ecto.Changeset
      @primary_key {:id, :binary_id, autogenerate: true}
      @foreign_key_type :binary_id
      @timestamps_opts [type: :utc_datetime]
    end
  end
end
