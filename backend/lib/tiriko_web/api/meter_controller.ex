defmodule TirikoWeb.API.MeterController do
  use TirikoWeb, :controller
  alias Tiriko.{Metering, Network, Settings}
  alias TirikoWeb.API.Serializer, as: S

  action_fallback TirikoWeb.API.Fallback

  @ranges %{"day" => {"1 hour", 1}, "week" => {"1 day", 7}, "month" => {"1 day", 31}, "year" => {"1 month", 366}}

  def series(conn, %{"id" => id} = p) do
    {bucket, days} = Map.get(@ranges, p["range"] || "week", @ranges["week"])
    to = DateTime.utc_now(:second)
    from = Settings.local_midnight_utc(Date.add(Settings.local_today(), -(days - 1)))
    meter = Network.get_meter!(id)

    json(conn, %{meter: S.meter(meter), bucket: bucket,
      points: Metering.series(id, bucket, from, to) |> Enum.map(&%{at: &1.at, litres: S.num(&1.litres)})})
  end

  @doc "Owner opens or closes a valve directly (sales points). Buildings use /buildings/:id/supply."
  def valve(conn, %{"id" => id, "action" => action}) when action in ["open", "close"] do
    meter = Network.get_meter!(id)
    user = conn.assigns.current_user

    with {:ok, va} <- Tiriko.Devices.send_valve_command(user, meter, action, "manual #{action} from app by #{user.name}") do
      json(conn, %{valve_action: S.valve_action(va)})
    end
  end

  @doc "Manual reading (owner/admin only) with a photo of the meter (multipart `photo`)."
  def manual_reading(conn, %{"id" => id, "cumulative_l" => value} = p) do
    with {:ok, photo_path} <- store_photo(p["photo"]),
         {:ok, r} <- Metering.create_manual_reading(conn.assigns.current_user, %{
           meter_id: id, cumulative_l: value, note: p["note"], photo_path: photo_path,
           time: parse_time(p["time"])}) do
      json(conn, %{reading: %{time: r.time, cumulative_l: S.num(r.cumulative_l), photo_path: r.photo_path}})
    end
  end

  defp store_photo(%Plug.Upload{path: tmp, filename: name}) do
    dir = Application.get_env(:tiriko, :uploads_dir, "priv/uploads") |> Path.join("meter_photos")
    File.mkdir_p!(dir)
    file = "#{Ecto.UUID.generate()}#{Path.extname(name) |> String.downcase()}"
    File.cp!(tmp, Path.join(dir, file))
    {:ok, "meter_photos/#{file}"}
  end

  defp store_photo(_), do: {:error, :photo_required}

  defp parse_time(nil), do: DateTime.utc_now(:second)

  defp parse_time(t) do
    case DateTime.from_iso8601(t) do
      {:ok, dt, _} -> DateTime.truncate(dt, :second)
      _ -> DateTime.utc_now(:second)
    end
  end
end
