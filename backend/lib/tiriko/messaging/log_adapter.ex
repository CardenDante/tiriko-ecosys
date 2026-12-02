defmodule Tiriko.Messaging.LogAdapter do
  @moduledoc "Dev/test SMS adapter: logs instead of sending."
  require Logger

  def send_sms(to, body) do
    Logger.info("[SMS to #{to}] #{body}")
    {:ok, "log-" <> Integer.to_string(System.unique_integer([:positive]))}
  end
end
