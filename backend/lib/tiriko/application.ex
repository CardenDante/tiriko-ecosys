defmodule Tiriko.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      TirikoWeb.Telemetry,
      Tiriko.Repo,
      {DNSCluster, query: Application.get_env(:tiriko, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Tiriko.PubSub},
      {Oban, Application.fetch_env!(:tiriko, Oban)},
      # One process per station controller, started on demand.
      {Registry, keys: :unique, name: Tiriko.Devices.Registry},
      {DynamicSupervisor, name: Tiriko.Devices.StationSupervisor, strategy: :one_for_one}
    ] ++
      mqtt_children() ++
      [
      # Start to serve requests, typically the last entry
        TirikoWeb.Endpoint
      ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Tiriko.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp mqtt_children do
    if Tiriko.Devices.Mqtt.enabled?(), do: [Tiriko.Devices.Mqtt], else: []
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    TirikoWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
