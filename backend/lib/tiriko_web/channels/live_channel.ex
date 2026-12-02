defmodule TirikoWeb.LiveChannel do
  @moduledoc """
  Live updates for the app. The app joins "live" and gets small events
  ("changed", %{scope: ...}) or full "alert" pushes; it then re-fetches what it
  shows. Events are coalesced to at most one per scope per second.
  """
  use Phoenix.Channel
  alias TirikoWeb.API.Serializer, as: S

  @impl true
  def join("live", _params, socket) do
    user = socket.assigns.user

    stations =
      if user.role == "attendant",
        do: [user.station_id],
        else: Tiriko.Network.list_stations(active_only: true) |> Enum.map(& &1.id)

    Enum.each(stations, &Phoenix.PubSub.subscribe(Tiriko.PubSub, "station:#{&1}"))

    if user.role in ~w(owner admin) do
      Tiriko.Alerts.subscribe()
      Tiriko.Payments.subscribe()
    end

    {:ok, assign(socket, :pending, MapSet.new())}
  end

  @impl true
  def handle_info({:station_update, id}, socket), do: {:noreply, schedule(socket, "station:#{id}")}
  def handle_info({:payment, _}, socket), do: {:noreply, schedule(socket, "payments")}

  def handle_info({:alert, id}, socket) do
    with {:ok, _} <- Ecto.UUID.cast(id), %{} = a <- Tiriko.Repo.get(Tiriko.Alerts.Alert, id) do
      push(socket, "alert", S.alert(Tiriko.Repo.preload(a, [:station, :handled_by])))
    end

    {:noreply, schedule(socket, "alerts")}
  end

  def handle_info({:flush, scope}, socket) do
    push(socket, "changed", %{scope: scope})
    {:noreply, assign(socket, :pending, MapSet.delete(socket.assigns.pending, scope))}
  end

  def handle_info(_, socket), do: {:noreply, socket}

  defp schedule(socket, scope) do
    if MapSet.member?(socket.assigns.pending, scope) do
      socket
    else
      Process.send_after(self(), {:flush, scope}, 1_000)
      assign(socket, :pending, MapSet.put(socket.assigns.pending, scope))
    end
  end
end
