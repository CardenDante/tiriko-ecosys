defmodule Tiriko.Repo do
  use Ecto.Repo,
    otp_app: :tiriko,
    adapter: Ecto.Adapters.Postgres
end
