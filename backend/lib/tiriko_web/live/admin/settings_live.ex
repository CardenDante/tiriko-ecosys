defmodule TirikoWeb.Admin.SettingsLive do
  use TirikoWeb, :live_view
  import TirikoWeb.Admin.Helpers
  alias Tiriko.Settings

  @groups [
    {"Business", [{"business_name", "Business name (in SMS)", :text}, {"paybill_number", "M-Pesa Paybill number", :text},
                  {"owner_alert_phones", "Owner phones for SMS alerts (comma separated)", :list}]},
    {"Billing", [{"bill_due_days", "Days to pay a bill", :int}, {"late_penalty_percent", "Late penalty (%)", :int}]},
    {"Supply control", [{"shutoff_after_overdue_days", "Close supply this many days after due date", :int},
                        {"warning_before_shutoff_days", "Warn this many days before closing", :int},
                        {"prepaid_low_credit_warning", "Warn prepaid customers below (KES)", :int}]},
    {"Alerts", [{"no_borehole_flow_minutes", "No borehole flow for (minutes)", :int},
                {"controller_offline_minutes", "Controller offline after (minutes)", :int},
                {"night_flow_start_hour", "Night starts (hour)", :int}, {"night_flow_end_hour", "Night ends (hour)", :int},
                {"night_flow_min_litres", "Night flow alert above (L)", :int},
                {"loss_alert_percent", "Loss alert above (%)", :int},
                {"valve_confirm_seconds", "Wait for valve confirmation (seconds)", :int}]}
  ]

  @impl true
  def mount(_p, _s, socket), do: {:ok, assign(socket, page_title: "Settings", values: Settings.all(), groups: @groups)}

  @impl true
  def handle_params(_, _, socket), do: {:noreply, socket}

  @impl true
  def handle_event("save", %{"s" => params}, socket) do
    for {_g, fields} <- @groups, {key, _label, type} <- fields, Map.has_key?(params, key) do
      value = cast(type, params[key])
      if value != socket.assigns.values[key], do: Settings.put(socket.assigns.actor, key, value)
    end

    {:noreply, socket |> assign(:values, Settings.all()) |> put_flash(:info, "Settings saved")}
  end

  defp cast(:int, v), do: (case Integer.parse(v || "") do {n, _} -> n; :error -> 0 end)
  defp cast(:list, v), do: v |> String.split(",", trim: true) |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))
  defp cast(:text, v), do: String.trim(v || "")

  defp display(v) when is_list(v), do: Enum.join(v, ", ")
  defp display(v), do: v

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header title="Settings" />
    <form phx-submit="save" class="space-y-6 max-w-3xl">
      <div :for={{group, fields} <- @groups} class="bg-white rounded-lg border border-base-300 p-6">
        <h2 class="font-semibold mb-4">{group}</h2>
        <div class="grid grid-cols-2 gap-4">
          <label :for={{key, label, type} <- fields} class="text-sm">
            <span class="block mb-1">{label}</span>
            <input name={"s[#{key}]"} value={display(@values[key])} type={if type == :int, do: "number", else: "text"} class="input w-full" />
          </label>
        </div>
      </div>
      <button class="btn btn-primary">Save settings</button>
    </form>
    """
  end
end
