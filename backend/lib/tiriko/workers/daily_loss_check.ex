defmodule Tiriko.Workers.DailyLossCheck do
  use Oban.Worker, queue: :default, max_attempts: 2
  @impl true
  def perform(_job), do: Tiriko.WaterBalance.check_losses()
end
