defmodule Tiriko.Devices.Mqtt do
  @moduledoc "MQTT connection to the Mosquitto broker (Tortoise311)."
  @client_id "tiriko-platform"

  def child_spec(_) do
    c = Application.get_env(:tiriko, :mqtt, [])

    server =
      if c[:tls] do
        {Tortoise311.Transport.SSL, host: c[:host], port: c[:port] || 8883,
         verify: :verify_peer, cacerts: :public_key.cacerts_get(), server_name_indication: to_charlist(c[:host])}
      else
        {Tortoise311.Transport.Tcp, host: c[:host] || "localhost", port: c[:port] || 1883}
      end

    opts =
      [client_id: c[:client_id] || @client_id, server: server,
       handler: {Tiriko.Devices.MqttHandler, []},
       subscriptions: [{"tiriko/+/up", 1}]]
      |> then(&if(c[:username], do: &1 ++ [user_name: c[:username], password: c[:password]], else: &1))

    %{id: __MODULE__, start: {Tortoise311.Connection, :start_link, [opts]}}
  end

  def publish(topic, payload) do
    if enabled?() do
      c = Application.get_env(:tiriko, :mqtt, [])
      Tortoise311.publish(c[:client_id] || @client_id, topic, payload, qos: 1)
    else
      # Tests / MQTT disabled: deliver to anyone listening locally (simulator).
      Phoenix.PubSub.broadcast(Tiriko.PubSub, "mqtt:out", {:mqtt_out, topic, payload})
      :ok
    end
  end

  def enabled?, do: Application.get_env(:tiriko, :mqtt, [])[:enabled] == true
end
