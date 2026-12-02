defmodule Tiriko.Settings do
  @moduledoc """
  Owner-adjustable settings (alert levels, supply-control rules, billing terms).
  Stored as JSON in the `settings` table; anything not stored uses the default.
  """
  import Ecto.Query
  alias Tiriko.Repo

  @defaults %{
    # Billing
    "bill_due_days" => 14,
    "late_penalty_percent" => 5,
    # Supply control
    "shutoff_after_overdue_days" => 7,
    "warning_before_shutoff_days" => 2,
    "prepaid_low_credit_warning" => 200,
    # Alerts
    "no_borehole_flow_minutes" => 120,
    "controller_offline_minutes" => 15,
    "night_flow_start_hour" => 0,
    "night_flow_end_hour" => 4,
    "night_flow_min_litres" => 50,
    "loss_alert_percent" => 10,
    "valve_confirm_seconds" => 60,
    # Business
    "business_name" => "Tiriko Water",
    "paybill_number" => "",
    "owner_alert_phones" => [],
    "timezone" => "Africa/Nairobi"
  }

  def defaults, do: @defaults

  def all do
    stored =
      from(s in "settings", select: {s.key, s.value})
      |> Repo.all()
      |> Map.new(fn {k, %{"v" => v}} -> {k, v} end)

    Map.merge(@defaults, stored)
  end

  def get(key) when is_binary(key) do
    case Repo.one(from s in "settings", where: s.key == ^key, select: s.value) do
      %{"v" => v} -> v
      nil -> Map.fetch!(@defaults, key)
    end
  end

  def put(actor, key, value) when is_map_key(@defaults, key) do
    now = DateTime.utc_now(:second)

    Repo.insert_all(
      "settings",
      [%{key: key, value: %{"v" => value}, inserted_at: now, updated_at: now}],
      on_conflict: {:replace, [:value, :updated_at]},
      conflict_target: :key
    )

    Tiriko.Audit.log(actor, "setting.update", nil, %{key: key, value: value})
    :ok
  end

  def put(_actor, key, _), do: {:error, {:unknown_setting, key}}

  @doc "Local (Nairobi) time helpers. Kenya has no DST: fixed UTC+3."
  def local_now, do: DateTime.utc_now() |> DateTime.add(3 * 3600) |> DateTime.to_naive()
  def local_today, do: local_now() |> NaiveDateTime.to_date()

  @doc "UTC instant of local midnight at the start of `date`."
  def local_midnight_utc(%Date{} = date) do
    date |> DateTime.new!(~T[00:00:00], "Etc/UTC") |> DateTime.add(-3 * 3600)
  end
end
