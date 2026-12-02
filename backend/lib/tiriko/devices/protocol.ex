defmodule Tiriko.Devices.Protocol do
  @moduledoc """
  The message format between the platform and the station controllers.
  This is the only module that knows the wire format, so adapting it to the
  exact UC300 configuration (or a Node-RED / gateway bridge in front of it)
  is a change here only.

  Topics (per controller):
    tiriko/<controller_id>/up    controller → platform: readings, valve states, acks
    tiriko/<controller_id>/down  platform → controller: valve commands

  Uplink JSON (all keys optional except readings):
    {"ts": 1764680000,                 # unix seconds of the sample (buffered data keeps its own ts)
     "readings": {"ch1": 123456.7},     # cumulative litres per meter channel
     "flow": {"ch1": 12.5},             # litres/minute (optional)
     "valves": {"ch3": "open"},         # current valve states
     "ack": {"id": "<command id>", "result": "ok" | "error", "dispensed_l": 20.1}}

  A batch of buffered samples may be sent as {"batch": [<uplink>, ...]}.

  Milesight UC300 "flat" payloads, where meter values sit at the top level
  (e.g. {"modbus_chn_1": 123.4, "modbus_chn_2": 55}), are accepted too:
  every numeric top-level key is treated as a channel.

  Downlink JSON:
    {"id": "<command id>", "action": "open" | "close", "channel": "ch3",
     "litres": 20}                      # optional: close by itself after these litres (pay-then-dispense)
  """

  @reserved ~w(ts time batch readings flow valves ack device_id devEUI sn)

  def uplink_topic(controller_id), do: "tiriko/#{controller_id}/up"
  def downlink_topic(controller_id), do: "tiriko/#{controller_id}/down"

  @doc "Parses a topic into {:up, controller_id} or :unknown."
  def parse_topic(topic) do
    case String.split(topic, "/") do
      ["tiriko", cid, "up"] -> {:up, cid}
      _ -> :unknown
    end
  end

  @doc "Decodes an uplink into a list of samples."
  def decode(payload) when is_binary(payload) do
    case Jason.decode(payload) do
      {:ok, %{"batch" => list}} when is_list(list) -> {:ok, Enum.map(list, &normalize/1)}
      {:ok, %{} = map} -> {:ok, [normalize(map)]}
      _ -> {:error, :invalid_json}
    end
  end

  defp normalize(map) do
    readings =
      case map["readings"] do
        %{} = r -> r
        _ -> for {k, v} <- map, k not in @reserved, is_number(v), into: %{}, do: {k, v}
      end

    %{
      time: parse_ts(map["ts"] || map["time"]),
      readings: readings,
      flow: map["flow"] || %{},
      valves: map["valves"] || %{},
      ack: map["ack"]
    }
  end

  defp parse_ts(ts) when is_integer(ts), do: DateTime.from_unix!(ts)
  defp parse_ts(ts) when is_float(ts), do: DateTime.from_unix!(trunc(ts))

  defp parse_ts(ts) when is_binary(ts) do
    case DateTime.from_iso8601(ts) do
      {:ok, dt, _} -> dt
      _ -> DateTime.utc_now()
    end
  end

  defp parse_ts(_), do: DateTime.utc_now()

  def encode_command(%{id: id, action: action, channel: channel} = cmd) do
    %{"id" => id, "action" => action, "channel" => channel}
    |> then(&if(cmd[:litres], do: Map.put(&1, "litres", Decimal.to_float(cmd.litres)), else: &1))
    |> Jason.encode!()
  end
end
