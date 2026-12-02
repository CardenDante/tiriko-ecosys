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
      # Start a worker by calling: Tiriko.Worker.start_link(arg)
      # {Tiriko.Worker, arg},
      # Start to serve requests, typically the last entry
      TirikoWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Tiriko.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    TirikoWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
