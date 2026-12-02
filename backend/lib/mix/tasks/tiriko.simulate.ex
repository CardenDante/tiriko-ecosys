defmodule Mix.Tasks.Tiriko.Simulate do
  @shortdoc "Simulates the station controllers over MQTT (dev only)"
  @moduledoc "mix tiriko.simulate [--interval 5000]"
  use Mix.Task

  @impl true
  def run(args) do
    {opts, _} = OptionParser.parse!(args, strict: [interval: :integer])
    Application.put_env(:tiriko, :mqtt, Keyword.put(Application.get_env(:tiriko, :mqtt, []), :enabled, false))
    # This process is only a fake controller: no jobs, no web server.
    Application.put_env(:tiriko, Oban, Keyword.merge(Application.get_env(:tiriko, Oban), queues: false, plugins: false))
    Application.put_env(:tiriko, TirikoWeb.Endpoint, Keyword.put(Application.get_env(:tiriko, TirikoWeb.Endpoint), :server, false))
    Mix.Task.run("app.start")
    {:ok, _} = Tiriko.Devices.Simulator.start_link(interval: opts[:interval] || 5_000)
    Process.sleep(:infinity)
  end
end
