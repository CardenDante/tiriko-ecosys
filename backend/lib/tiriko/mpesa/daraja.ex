defmodule Tiriko.Mpesa.Daraja do
  @moduledoc """
  Safaricom Daraja API client: OAuth token, C2B URL registration and STK push.

  Configure in runtime.exs (`config :tiriko, :mpesa, ...`):
  env ("sandbox" | "production"), consumer_key, consumer_secret, shortcode,
  passkey, callback_base_url.
  """
  require Logger

  def config, do: Application.get_env(:tiriko, :mpesa, [])
  def configured?, do: config()[:consumer_key] not in [nil, ""]

  defp base_url do
    if config()[:env] == "production",
      do: "https://api.safaricom.co.ke",
      else: "https://sandbox.safaricom.co.ke"
  end

  @doc "OAuth access token, cached until shortly before it expires."
  def token do
    case :persistent_term.get({__MODULE__, :token}, nil) do
      {tok, exp} when is_binary(tok) ->
        if System.monotonic_time(:second) < exp, do: {:ok, tok}, else: fetch_token()

      _ ->
        fetch_token()
    end
  end

  defp fetch_token do
    c = config()

    case Req.get(base_url() <> "/oauth/v1/generate?grant_type=client_credentials",
           auth: {:basic, "#{c[:consumer_key]}:#{c[:consumer_secret]}"}, retry: false) do
      {:ok, %{status: 200, body: %{"access_token" => tok, "expires_in" => exp}}} ->
        exp = String.to_integer("#{exp}") - 60
        :persistent_term.put({__MODULE__, :token}, {tok, System.monotonic_time(:second) + exp})
        {:ok, tok}

      other ->
        Logger.error("Daraja token failed: #{inspect(other)}")
        {:error, :token}
    end
  end

  @doc "Registers our C2B validation and confirmation URLs with Safaricom (run once per shortcode)."
  def register_c2b_urls do
    c = config()

    post("/mpesa/c2b/v2/registerurl", %{
      "ShortCode" => c[:shortcode],
      "ResponseType" => "Completed",
      "ConfirmationURL" => c[:callback_base_url] <> "/api/mpesa/c2b/confirmation/#{c[:callback_secret]}",
      "ValidationURL" => c[:callback_base_url] <> "/api/mpesa/c2b/validation/#{c[:callback_secret]}"
    })
  end

  @doc """
  Sends an STK push (payment prompt on the buyer's phone).
  Returns {:ok, %{"CheckoutRequestID" => ...}}.
  """
  def stk_push(phone, amount, account_ref, description) do
    c = config()
    ts = Calendar.strftime(DateTime.add(DateTime.utc_now(), 3 * 3600), "%Y%m%d%H%M%S")
    password = Base.encode64("#{c[:shortcode]}#{c[:passkey]}#{ts}")

    post("/mpesa/stkpush/v1/processrequest", %{
      "BusinessShortCode" => c[:shortcode],
      "Password" => password,
      "Timestamp" => ts,
      "TransactionType" => "CustomerPayBillOnline",
      "Amount" => amount |> Decimal.new() |> Decimal.round(0, :up) |> Decimal.to_integer(),
      "PartyA" => phone,
      "PartyB" => c[:shortcode],
      "PhoneNumber" => phone,
      "CallBackURL" => c[:callback_base_url] <> "/api/mpesa/stk/callback/#{c[:callback_secret]}",
      "AccountReference" => String.slice(account_ref, 0, 12),
      "TransactionDesc" => String.slice(description, 0, 13)
    })
  end

  defp post(path, body) do
    with {:ok, tok} <- token() do
      case Req.post(base_url() <> path, json: body, auth: {:bearer, tok}, retry: false) do
        {:ok, %{status: s, body: body}} when s in 200..299 -> {:ok, body}
        {:ok, %{body: body}} -> {:error, body}
        {:error, e} -> {:error, e}
      end
    end
  end
end
