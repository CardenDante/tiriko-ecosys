defmodule TirikoWeb.API.ReportController do
  @moduledoc "Monthly summary for the app's Reports screen."
  use TirikoWeb, :controller
  import Ecto.Query
  alias Tiriko.{Repo, Settings, WaterBalance, Payments}
  alias Tiriko.Billing.Bill
  alias TirikoWeb.API.Serializer, as: S

  def monthly(conn, params) do
    first =
      case Date.from_iso8601((params["month"] || "") <> "-01") do
        {:ok, d} -> d
        _ -> Date.beginning_of_month(Settings.local_today())
      end

    from = Settings.local_midnight_utc(first)
    to = Enum.min([Settings.local_midnight_utc(Date.add(Date.end_of_month(first), 1)), DateTime.utc_now(:second)], DateTime)
    bal = WaterBalance.compute(from, to)

    bills =
      from(b in Bill, where: b.period_start == ^first,
        select: %{count: count(b.id), billed: coalesce(sum(b.amount), 0), paid: coalesce(sum(b.paid_amount), 0)})
      |> Repo.one()

    json(conn, %{
      month: Calendar.strftime(first, "%Y-%m"),
      collected: S.num(Payments.total_received(from, to)),
      bills: %{count: bills.count, billed: S.num(bills.billed), paid: S.num(bills.paid)},
      stations:
        bal.stations
        |> Map.values()
        |> Enum.sort_by(&{&1.station.kind != "main", &1.station.name})
        |> Enum.map(&Map.put(S.balance(&1), :station, S.station(&1.station)))
    })
  end
end
