defmodule Tiriko.Workers.ConfirmValve do
  @moduledoc "Checks a valve command was confirmed; resends it, and alerts after the last try."
  use Oban.Worker, queue: :devices, max_attempts: 1
  alias Tiriko.{Repo, Alerts, Settings}
  alias Tiriko.Devices.ValveAction

  @max_sends 3

  @impl true
  def perform(%Oban.Job{args: %{"valve_action_id" => id}}) do
    va = Repo.get!(ValveAction, id) |> Repo.preload(meter: :station)

    cond do
      va.status == "confirmed" ->
        :ok

      va.attempts < @max_sends ->
        Tiriko.Devices.transmit(va, va.meter)
        %{valve_action_id: id} |> new(schedule_in: Settings.get("valve_confirm_seconds")) |> Oban.insert!()
        :ok

      true ->
        va |> Ecto.Changeset.change(status: "failed") |> Repo.update!()

        Alerts.raise_alert(:valve_failed, meter: va.meter, severity: "critical",
          message: "#{va.meter.name} (#{va.meter.station.name}): valve did not confirm #{va.action} after #{va.attempts} tries.")

        :ok
    end
  end
end
