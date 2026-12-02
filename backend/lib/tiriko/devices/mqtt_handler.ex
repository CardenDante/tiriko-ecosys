defmodule Tiriko.Devices.MqttHandler do
  @moduledoc "Receives every uplink from the broker and hands it to the station's process."
  use Tortoise311.Handler
  require Logger

  def init(args), do: {:ok, args}

  def connection(status, state) do
    Logger.info("MQTT connection #{status}")
    {:ok, state}
  end

  def handle_message(topic_levels, payload, state) do
    topic = Enum.join(topic_levels, "/")

    case Tiriko.Devices.Protocol.parse_topic(topic) do
      {:up, controller_id} -> Tiriko.Devices.handle_uplink(controller_id, payload)
      :unknown -> Logger.debug("MQTT ignored topic #{topic}")
    end

    {:ok, state}
  end

  def subscription(_status, _filter, state), do: {:ok, state}
  def terminate(_reason, _state), do: :ok
end
