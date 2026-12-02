defmodule Tiriko.Workers.HealthCheck do
  @moduledoc "Every few minutes: controllers offline? borehole pumping?"
  use Oban.Worker, queue: :default, max_attempts: 1
  @impl true
  def perform(_job), do: Tiriko.Devices.check_health()
end
