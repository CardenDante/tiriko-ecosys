defmodule TirikoWeb.Admin.MeterLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers
  alias Tiriko.{Network, Metering}
  alias Tiriko.Network.Meter

  @impl true
  def mount(_p, _s, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Meters")
     |> assign(:station_options, options(Network.list_stations()))
     |> allow_upload(:photo, accept: ~w(.jpg .jpeg .png .webp .heic), max_entries: 1, max_file_size: 10_000_000)}
  end

  @impl true
  def handle_params(params, _url, socket) do
    socket = assign(socket, :meters, Network.list_meters(active_only: params["all"] != "true"))

    socket =
      case socket.assigns.live_action do
        :new ->
          assign(socket, meter: %Meter{}, form: to_form(Network.change_meter(%Meter{})))

        :edit ->
          m = Network.get_meter!(params["id"])
          assign(socket, meter: m, form: to_form(Network.change_meter(m)))

        :replace ->
          m = Network.get_meter!(params["id"])
          assign(socket, meter: m, form: to_form(%{"end_reading_l" => m.last_reading_l, "serial" => "", "name" => m.name,
            "start_reading_l" => "0", "litres_per_pulse" => m.litres_per_pulse, "size_dn" => m.size_dn}, as: :replace))

        :reading ->
          m = Network.get_meter!(params["id"])
          assign(socket, meter: m, form: to_form(%{"cumulative_l" => "", "note" => ""}, as: :reading),
            recent: Metering.recent_readings(m.id, 10))

        :index ->
          socket
      end

    {:noreply, socket}
  end

  @impl true
  def handle_event("validate", %{"meter" => p}, socket),
    do: {:noreply, assign(socket, :form, to_form(Network.change_meter(socket.assigns.meter, p), action: :validate))}

  def handle_event("validate", _p, socket), do: {:noreply, socket}

  def handle_event("save", %{"meter" => p}, socket) do
    result =
      if socket.assigns.meter.id,
        do: Network.update_meter(socket.assigns.actor, socket.assigns.meter, p),
        else: Network.create_meter(socket.assigns.actor, p)

    case result do
      {:ok, _} -> {:noreply, socket |> put_flash(:info, "Meter saved") |> push_patch(to: ~p"/admin/meters")}
      {:error, cs} -> {:noreply, assign(socket, :form, to_form(cs))}
    end
  end

  def handle_event("replace", %{"replace" => p}, socket) do
    attrs = Map.take(p, ~w(serial name start_reading_l litres_per_pulse size_dn install_date))

    case Network.replace_meter(socket.assigns.actor, socket.assigns.meter, p["end_reading_l"], attrs) do
      {:ok, _} -> {:noreply, socket |> put_flash(:info, "Meter replaced") |> push_patch(to: ~p"/admin/meters")}
      {:error, cs} -> {:noreply, put_flash(socket, :error, "Could not replace: #{inspect(Ecto.Changeset.traverse_errors(cs, &elem(&1, 0)))}")}
    end
  end

  def handle_event("reading", %{"reading" => p}, socket) do
    photo =
      consume_uploaded_entries(socket, :photo, fn %{path: tmp}, entry ->
        dir = Application.get_env(:tiriko, :uploads_dir, "priv/uploads") |> Path.join("meter_photos")
        File.mkdir_p!(dir)
        name = "#{Ecto.UUID.generate()}#{Path.extname(entry.client_name) |> String.downcase()}"
        File.cp!(tmp, Path.join(dir, name))
        {:ok, "meter_photos/#{name}"}
      end)
      |> List.first()

    attrs = %{meter_id: socket.assigns.meter.id, cumulative_l: p["cumulative_l"], note: p["note"],
      photo_path: photo, time: DateTime.utc_now(:second)}

    case Metering.create_manual_reading(socket.assigns.actor, attrs) do
      {:ok, _} -> {:noreply, socket |> put_flash(:info, "Reading saved") |> push_patch(to: ~p"/admin/meters")}
      {:error, %Ecto.Changeset{} = cs} ->
        {:noreply, put_flash(socket, :error, "Not saved: #{inspect(Ecto.Changeset.traverse_errors(cs, &elem(&1, 0)))}")}
      {:error, e} -> {:noreply, put_flash(socket, :error, "Not saved: #{inspect(e)}")}
    end
  end

  @kinds [{"Borehole outlet (WRA meter)", "borehole"}, {"Station inlet", "inlet"},
          {"Sales point (jerrican / truck)", "sales_point"}, {"Building", "building"}]

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :kinds, @kinds)

    ~H"""
    <.page_header title="Meters">
      Every meter wired to a station controller. The channel is the name the controller uses for the meter.
      <:actions><.button patch={~p"/admin/meters/new"} variant="primary">Add meter</.button></:actions>
    </.page_header>

    <.form_panel :if={@live_action in [:new, :edit]} title={if @meter.id, do: "Edit meter", else: "New meter"} back={~p"/admin/meters"}>
      <.form for={@form} phx-change="validate" phx-submit="save">
        <div class="grid grid-cols-2 gap-x-4">
          <.input field={@form[:station_id]} type="select" label="Station" prompt="Choose…" options={@station_options} />
          <.input field={@form[:kind]} type="select" label="Kind" options={@kinds} />
          <.input field={@form[:name]} label="Name" />
          <.input field={@form[:serial]} label="Serial number" />
          <.input field={@form[:channel]} label="Controller channel" />
          <.input field={@form[:size_dn]} type="number" label="Size (DN)" />
          <.input field={@form[:litres_per_pulse]} type="number" step="any" label="Litres per pulse / unit" />
          <.input field={@form[:start_reading_l]} type="number" step="any" label="Start reading (L)" />
          <.input field={@form[:install_date]} type="date" label="Install date" />
          <.input field={@form[:has_valve]} type="checkbox" label="Has a valve" />
        </div>
        <.button variant="primary" phx-disable-with="Saving…">Save</.button>
      </.form>
    </.form_panel>

    <.form_panel :if={@live_action == :replace} title={"Replace #{@meter.name}"} back={~p"/admin/meters"}>
      <p class="text-sm opacity-70 mb-4">
        The old meter is retired with its final reading. The new meter takes over the same channel, sales point or building.
      </p>
      <.form for={@form} phx-submit="replace">
        <div class="grid grid-cols-2 gap-x-4">
          <.input field={@form[:end_reading_l]} type="number" step="any" label="Old meter final reading (L)" required />
          <.input field={@form[:serial]} label="New meter serial" required />
          <.input field={@form[:name]} label="New meter name" />
          <.input field={@form[:start_reading_l]} type="number" step="any" label="New meter start reading (L)" />
          <.input field={@form[:litres_per_pulse]} type="number" step="any" label="Litres per pulse / unit" />
          <.input field={@form[:size_dn]} type="number" label="Size (DN)" />
        </div>
        <.button variant="primary" data-confirm="Replace this meter?">Replace meter</.button>
      </.form>
    </.form_panel>

    <.form_panel :if={@live_action == :reading} title={"Manual reading: #{@meter.name}"} back={~p"/admin/meters"}>
      <p class="text-sm opacity-70 mb-4">
        Only when the meter has been offline for a long time. A photo of the meter is required; your name is logged.
      </p>
      <.form for={@form} phx-submit="reading" phx-change="validate">
        <.input field={@form[:cumulative_l]} type="number" step="any" label="Meter register (litres)" required />
        <.input field={@form[:note]} label="Note" />
        <div class="mb-4">
          <label class="text-sm font-medium">Photo of the meter</label>
          <.live_file_input upload={@uploads.photo} class="file-input file-input-sm w-full mt-1" />
          <p :for={e <- @uploads.photo.entries} class="text-xs mt-1">{e.client_name} — {e.progress}%</p>
        </div>
        <.button variant="primary">Save reading</.button>
      </.form>
      <h3 class="font-medium mt-6 mb-2 text-sm">Recent readings</h3>
      <div :for={r <- @recent} class="text-xs flex justify-between border-b border-base-200 py-1">
        <span>{dt(r.time)}</span><span>{litres(r.cumulative_l)}</span><span>{r.source}</span>
      </div>
    </.form_panel>

    <.table id="meters" rows={@meters}>
      <:col :let={m} label="Meter">{m.name}<div class="text-xs opacity-60">{m.serial}</div></:col>
      <:col :let={m} label="Station">{m.station.name}</:col>
      <:col :let={m} label="Kind">{m.kind}</:col>
      <:col :let={m} label="Channel">{m.channel}</:col>
      <:col :let={m} label="Register">{litres(m.last_reading_l)}</:col>
      <:col :let={m} label="Last reading">{dt(m.last_reading_at)}</:col>
      <:col :let={m} label="Valve">{if m.has_valve, do: m.valve_state, else: "—"}</:col>
      <:action :let={m}>
        <.link patch={~p"/admin/meters/#{m.id}/edit"}>Edit</.link>
        <.link :if={m.active} patch={~p"/admin/meters/#{m.id}/reading"} class="ml-3">Reading</.link>
        <.link :if={m.active} patch={~p"/admin/meters/#{m.id}/replace"} class="ml-3">Replace</.link>
      </:action>
    </.table>
    """
  end
end
