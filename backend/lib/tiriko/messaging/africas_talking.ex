defmodule Tiriko.Messaging.AfricasTalking do
  @moduledoc """
  Africa's Talking SMS. Config: `config :tiriko, :africas_talking,
  username: ..., api_key: ..., sender_id: ... (optional)`.
  Username "sandbox" uses the sandbox endpoint.
  """
  def send_sms(to, body) do
    c = Application.get_env(:tiriko, :africas_talking, [])

    url =
      if c[:username] == "sandbox",
        do: "https://api.sandbox.africastalking.com/version1/messaging",
        else: "https://api.africastalking.com/version1/messaging"

    form =
      [username: c[:username], to: to, message: body]
      |> then(&if(c[:sender_id] not in [nil, ""], do: &1 ++ [from: c[:sender_id]], else: &1))

    case Req.post(url, form: form, headers: [apikey: c[:api_key], accept: "application/json"], retry: false) do
      {:ok, %{status: s, body: %{"SMSMessageData" => %{"Recipients" => [r | _]}}}} when s in 200..299 ->
        if r["status"] in ["Success", "Sent", "Queued"],
          do: {:ok, r["messageId"]},
          else: {:error, r["status"]}

      {:ok, %{status: s, body: body}} ->
        {:error, {s, body}}

      {:error, e} ->
        {:error, e}
    end
  end
end
