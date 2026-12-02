defmodule Tiriko.Devices.Simulator do
  @moduledoc """
  Pretends to be the station controllers, for development and demos.

  Every `interval` ms it publishes, for each station, the cumulative register
  of every meter to `tiriko/<controller_id>/up`, with plausible flows: the
  borehole pumps into the main tanks, station inlets receive water, sales
  points and buildings use it (plus a little loss). Open/close commands on
  `tiriko/+/down` are acknowledged and change whether that valve's meter flows.

  Start with `mix tiriko.simulate`. Never runs in production.
  """
  use GenServer
  require Logger
  import Ecto.Query
  alias Tiriko.Repo
  alias Tiriko.Network.{Meter, Station}

  @client_id "tiriko-simulator"

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(opts) do
    interval = Keyword.get(opts, :interval, 5_000)
    c = Application.get_env(:tiriko, :mqtt, [])

    {:ok, _} =
      Tortoise311.Connection.start_link(
        client_id: @client_id,
        server: {Tortoise311.Transport.Tcp, host: c[:host] || "localhost", port: c[:port] || 1883},
        handler: {Tiriko.Devices.Simulator.Handler, [self()]},
        subscriptions: [{"tiriko/+/down", 1}]
      )

    stations = Repo.all(from s in Station, where: s.active and not is_nil(s.controller_id))
    meters = Repo.all(from m in Meter, where: m.active)

    registers = Map.new(meters, &{&1.id, Decimal.to_float(&1.last_reading_l || &1.start_reading_l)})
    valves = Map.new(meters, &{&1.id, &1.valve_state != "closed"})

    :timer.send_interval(interval, :tick)
    Logger.info("Simulator: #{length(stations)} controllers, #{length(meters)} meters, every #{interval} ms")

    {:ok, %{stations: stations, meters: meters, registers: registers, valves: valves, interval: interval, dispense: %{}}}
  end

  @impl true
  def handle_info(:tick, state) do
    secs = state.interval / 1000
    hour = DateTime.utc_now() |> DateTime.add(3 * 3600) |> Map.get(:hour)
    day = if hour in 6..20, do: 1.0, else: 0.15

    registers =
      Map.new(state.meters, fn m ->
        flowing = not m.has_valve or state.valves[m.id]

        lpm =
          case m.kind do
            "borehole" -> if hour in 5..22, do: 180.0, else: 0.0
            "inlet" -> 70.0 * day
            "sales_point" -> if flowing and :rand.uniform() < 0.3 * day, do: 25.0 + :rand.uniform() * 40, else: 0.0
            "building" -> if flowing, do: (8.0 + :rand.uniform() * 12) * day, else: 0.0
          end

        {m.id, state.registers[m.id] + lpm * secs / 60}
      end)

    for s <- state.stations do
      ms = Enum.filter(state.meters, &(&1.station_id == s.id))

      payload =
        Jason.encode!(%{
          ts: System.system_time(:second),
          readings: Map.new(ms, &{&1.channel, Float.round(registers[&1.id], 3)}),
          valves: for(m <- ms, m.has_valve, into: %{}, do: {m.channel, if(state.valves[m.id], do: "open", else: "closed")})
        })

      Tortoise311.publish(@client_id, "tiriko/#{s.controller_id}/up", payload, qos: 1)
    end

    {:noreply, %{state | registers: registers}}
  end

  def handle_info({:down, controller_id, payload}, state) do
    with {:ok, %{"id" => id, "action" => action, "channel" => ch}} <- Jason.decode(payload),
         %Station{} = s <- Enum.find(state.stations, &(&1.controller_id == controller_id)),
         %Meter{} = m <- Enum.find(state.meters, &(&1.station_id == s.id and &1.channel == ch)) do
      Logger.info("Simulator: #{controller_id} #{ch} #{action}")
      valves = Map.put(state.valves, m.id, action == "open")
      ack = Jason.encode!(%{ts: System.system_time(:second), ack: %{id: id, result: "ok"}, valves: %{ch => if(action == "open", do: "open", else: "closed")}})
      Process.send_after(self(), {:publish, "tiriko/#{controller_id}/up", ack}, 1_500)
      {:noreply, %{state | valves: valves}}
    else
      _ -> {:noreply, state}
    end
  end

  def handle_info({:publish, topic, payload}, state) do
    Tortoise311.publish(@client_id, topic, payload, qos: 1)
    {:noreply, state}
  end

  # QoS 1 publish acknowledgements from Tortoise311.
  def handle_info(_msg, state), do: {:noreply, state}

  defmodule Handler do
    @moduledoc false
    use Tortoise311.Handler
    def init([pid]), do: {:ok, pid}
    def connection(_s, pid), do: {:ok, pid}
    def subscription(_s, _f, pid), do: {:ok, pid}
    def terminate(_r, _pid), do: :ok

    def handle_message(["tiriko", cid, "down"], payload, pid) do
      send(pid, {:down, cid, payload})
      {:ok, pid}
    end

    def handle_message(_t, _p, pid), do: {:ok, pid}
  end
end
