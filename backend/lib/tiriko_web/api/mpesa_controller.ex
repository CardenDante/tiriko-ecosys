defmodule TirikoWeb.API.MpesaController do
  @moduledoc """
  Safaricom Daraja callbacks. URLs carry a secret path segment
  (MPESA_CALLBACK_SECRET) because Daraja does not sign its requests.
  """
  use TirikoWeb, :controller
  require Logger

  plug :check_secret

  def c2b_validation(conn, _params) do
    # Accept every payment; unknown account numbers go to the review list.
    json(conn, %{"ResultCode" => "0", "ResultDesc" => "Accepted"})
  end

  def c2b_confirmation(conn, params) do
    case Tiriko.Payments.record_c2b(Map.drop(params, ["secret"])) do
      {:ok, _} -> :ok
      other -> Logger.error("C2B confirmation not recorded: #{inspect(other)} #{inspect(params)}")
    end

    json(conn, %{"ResultCode" => "0", "ResultDesc" => "Success"})
  end

  def stk_callback(conn, params) do
    # Pay-then-dispense sales (Phase 2) complete here.
    Logger.info("STK callback: #{inspect(params)}")
    Phoenix.PubSub.broadcast(Tiriko.PubSub, "mpesa:stk", {:stk_callback, params})
    json(conn, %{"ResultCode" => "0", "ResultDesc" => "Success"})
  end

  defp check_secret(conn, _) do
    expected = Application.get_env(:tiriko, :mpesa)[:callback_secret]

    if is_binary(expected) and Plug.Crypto.secure_compare(conn.path_params["secret"] || "", expected),
      do: conn,
      else: conn |> send_resp(404, "") |> halt()
  end
end
