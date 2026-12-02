defmodule TirikoWeb.Admin.ExportController do
  use TirikoWeb, :controller
  alias Elixlsx.{Workbook, Sheet}
  alias Tiriko.{Payments, Billing}
  alias TirikoWeb.API.Serializer, as: S

  def show(conn, %{"kind" => kind}) do
    user = conn.assigns.current_scope.user

    if user.role not in ~w(owner admin) do
      conn |> put_status(403) |> text("forbidden")
    else
      {name, rows} = sheet(kind)
      {:ok, {_, bin}} = Workbook.append_sheet(%Workbook{}, %Sheet{name: name, rows: rows}) |> Elixlsx.write_to_memory("x.xlsx")
      Tiriko.Audit.log(user, "export.#{kind}")

      send_download(conn, {:binary, bin},
        filename: "tiriko-#{kind}-#{Date.to_iso8601(Tiriko.Settings.local_today())}.xlsx",
        content_type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
    end
  end

  defp sheet("payments") do
    rows =
      for p <- Payments.list_payments(limit: 100_000) do
        [TirikoWeb.Admin.Helpers.dt(p.received_at), p.mpesa_code || "", p.method, S.num(p.amount), p.phone || "",
         p.payer_name || "", p.account_ref || "", (p.building_account && p.building_account.name) || "", p.status]
      end

    {"Payments", [["Time", "M-Pesa code", "Method", "Amount (KES)", "Phone", "Name", "Account typed", "Building", "Status"] | rows]}
  end

  defp sheet("bills") do
    rows =
      for b <- Billing.list_bills() do
        [b.number, b.building_account.name, b.building_account.account_number, Date.to_iso8601(b.period_start),
         S.num(b.volume_l), S.num(b.amount), S.num(b.paid_amount), Date.to_iso8601(b.due_date), b.status]
      end

    {"Bills", [["Bill", "Building", "Account", "Period", "Litres", "Amount (KES)", "Paid", "Due", "Status"] | rows]}
  end
end
