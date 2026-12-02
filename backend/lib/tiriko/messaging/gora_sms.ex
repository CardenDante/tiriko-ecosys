defmodule Tiriko.Messaging.GoraSms do
  @moduledoc """
  SMS through the Gora bulk SMS API (form POST, success = status 222).

  Env: SMS_API_URL, SMS_API_CLIENT_ID, SMS_API_KEY, SMS_API_SECRET,
  SMS_SERVICE_ID (default "6015").
  """
  require Logger

  def configured? do
    c = config()
    Enum.all?([:url, :client_id, :key, :secret], &(c[&1] not in [nil, ""]))
  end

  defp config, do: Application.get_env(:tiriko, :gora_sms, [])

  def send_sms(to, body) do
    c = config()
    msisdn = Tiriko.Phone.normalize(to)

    form = [
      apiClientID: c[:client_id],
      key: c[:key],
      secret: c[:secret],
      txtMessage: body,
      MSISDN: msisdn,
      serviceID: c[:service_id] || "6015"
    ]

    case Req.post(c[:url], form_multipart: form, retry: false, receive_timeout: 15_000) do
      {:ok, %{status: 200, body: %{"status" => 222} = data}} ->
        {:ok, to_string(data["unique_id"])}

      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        case Jason.decode(body) do
          {:ok, %{"status" => 222} = data} -> {:ok, to_string(data["unique_id"])}
          {:ok, data} -> {:error, {data["status"], data["status_message"]}}
          _ -> {:error, {:bad_response, String.slice(body, 0, 200)}}
        end

      {:ok, %{status: 200, body: %{} = data}} ->
        {:error, {data["status"], data["status_message"]}}

      {:ok, %{status: s}} ->
        {:error, {:http, s}}

      {:error, e} ->
        {:error, e}
    end
  end
end
