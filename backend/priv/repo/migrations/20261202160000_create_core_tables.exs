defmodule Tiriko.Repo.Migrations.CreateCoreTables do
  use Ecto.Migration

  # Money is stored in KES as numeric(12,2); volumes in litres as numeric(16,3).

  def change do
    execute "CREATE EXTENSION IF NOT EXISTS timescaledb", ""

    alter table(:users) do
      add :name, :string
      add :phone, :string
      add :role, :string, null: false, default: "owner"
      add :active, :boolean, null: false, default: true
      modify :email, :citext, null: true, from: {:citext, null: false}
    end

    create unique_index(:users, [:phone])

    create table(:stations, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :code, :string, null: false
      add :kind, :string, null: false
      add :location, :string
      add :controller_id, :string
      add :last_seen_at, :utc_datetime
      add :active, :boolean, null: false, default: true
      timestamps(type: :utc_datetime)
    end

    create unique_index(:stations, [:code])
    create unique_index(:stations, [:controller_id])

    create table(:meters, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :station_id, references(:stations, type: :binary_id, on_delete: :restrict), null: false
      add :name, :string, null: false
      add :serial, :string, null: false
      add :kind, :string, null: false
      add :size_dn, :integer
      add :litres_per_pulse, :decimal, precision: 12, scale: 6, null: false, default: 1
      add :channel, :string, null: false
      add :has_valve, :boolean, null: false, default: false
      add :valve_state, :string, null: false, default: "unknown"
      add :install_date, :date
      add :start_reading_l, :decimal, precision: 16, scale: 3, null: false, default: 0
      add :end_reading_l, :decimal, precision: 16, scale: 3
      add :removed_at, :utc_datetime
      add :replaces_meter_id, references(:meters, type: :binary_id, on_delete: :nilify_all)
      add :last_reading_l, :decimal, precision: 16, scale: 3
      add :last_reading_at, :utc_datetime
      add :active, :boolean, null: false, default: true
      timestamps(type: :utc_datetime)
    end

    create index(:meters, [:station_id])
    create unique_index(:meters, [:serial])
    # One active meter per controller channel.
    create unique_index(:meters, [:station_id, :channel],
             where: "active", name: :meters_active_channel_index)

    alter table(:stations) do
      add :inlet_meter_id, references(:meters, type: :binary_id, on_delete: :nilify_all)
    end

    # Time-series readings: cumulative register value of the meter, in litres.
    create table(:readings, primary_key: false) do
      add :meter_id, references(:meters, type: :binary_id, on_delete: :delete_all), null: false
      add :time, :utc_datetime, null: false
      add :cumulative_l, :decimal, precision: 16, scale: 3, null: false
      add :flow_lpm, :decimal, precision: 12, scale: 3
      add :source, :string, null: false, default: "device"
      add :entered_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :photo_path, :string
      add :note, :string
    end

    create unique_index(:readings, [:meter_id, :time])
    execute "SELECT create_hypertable('readings', 'time', chunk_time_interval => INTERVAL '7 days')", ""

    create table(:tariffs, primary_key: false) do
      add :id, :binary_id, primary_key: true
      # nil station = default for every station
      add :station_id, references(:stations, type: :binary_id, on_delete: :delete_all)
      add :kind, :string, null: false
      # jerrican: price per 20 L jerrican; truck/building: price per m3
      add :unit_price, :decimal, precision: 12, scale: 2, null: false
      add :fixed_charge, :decimal, precision: 12, scale: 2, null: false, default: 0
      add :effective_from, :date, null: false
      add :created_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      timestamps(type: :utc_datetime)
    end

    create index(:tariffs, [:kind, :station_id, :effective_from])

    create table(:sales_points, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :station_id, references(:stations, type: :binary_id, on_delete: :restrict), null: false
      add :meter_id, references(:meters, type: :binary_id, on_delete: :restrict), null: false
      add :name, :string, null: false
      add :kind, :string, null: false
      add :active, :boolean, null: false, default: true
      timestamps(type: :utc_datetime)
    end

    create index(:sales_points, [:station_id])

    create table(:building_accounts, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :station_id, references(:stations, type: :binary_id, on_delete: :restrict), null: false
      add :meter_id, references(:meters, type: :binary_id, on_delete: :nilify_all)
      add :name, :string, null: false
      add :contact_person, :string
      add :phone, :string
      add :account_number, :string, null: false
      add :billing_mode, :string, null: false, default: "postpaid"
      add :credit_balance, :decimal, precision: 12, scale: 2, null: false, default: 0
      add :auto_shutoff, :boolean, null: false, default: true
      add :supply_state, :string, null: false, default: "open"
      add :last_billed_reading_l, :decimal, precision: 16, scale: 3
      add :last_billed_at, :utc_datetime
      add :last_charged_reading_l, :decimal, precision: 16, scale: 3
      add :active, :boolean, null: false, default: true
      timestamps(type: :utc_datetime)
    end

    create unique_index(:building_accounts, [:account_number])
    create index(:building_accounts, [:station_id])

    alter table(:users) do
      add :station_id, references(:stations, type: :binary_id, on_delete: :nilify_all)
      add :building_account_id,
          references(:building_accounts, type: :binary_id, on_delete: :nilify_all)
    end

    create table(:bills, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :building_account_id,
          references(:building_accounts, type: :binary_id, on_delete: :restrict), null: false
      add :number, :string, null: false
      add :period_start, :date, null: false
      add :period_end, :date, null: false
      add :opening_reading_l, :decimal, precision: 16, scale: 3, null: false
      add :closing_reading_l, :decimal, precision: 16, scale: 3, null: false
      add :volume_l, :decimal, precision: 16, scale: 3, null: false
      add :unit_price, :decimal, precision: 12, scale: 2, null: false
      add :water_charge, :decimal, precision: 12, scale: 2, null: false
      add :fixed_charge, :decimal, precision: 12, scale: 2, null: false, default: 0
      add :penalty, :decimal, precision: 12, scale: 2, null: false, default: 0
      add :amount, :decimal, precision: 12, scale: 2, null: false
      add :paid_amount, :decimal, precision: 12, scale: 2, null: false, default: 0
      add :status, :string, null: false, default: "unpaid"
      add :due_date, :date, null: false
      add :sent_at, :utc_datetime
      timestamps(type: :utc_datetime)
    end

    create unique_index(:bills, [:number])
    create unique_index(:bills, [:building_account_id, :period_start])
    create index(:bills, [:status])

    create table(:sales, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :sales_point_id, references(:sales_points, type: :binary_id, on_delete: :restrict),
        null: false
      add :station_id, references(:stations, type: :binary_id, on_delete: :restrict), null: false
      add :kind, :string, null: false
      add :litres_paid, :decimal, precision: 12, scale: 3, null: false
      add :litres_dispensed, :decimal, precision: 12, scale: 3
      add :amount, :decimal, precision: 12, scale: 2, null: false
      add :method, :string, null: false
      add :phone, :string
      add :mpesa_code, :string
      add :checkout_request_id, :string
      add :status, :string, null: false, default: "pending_payment"
      add :attendant_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :start_reading_l, :decimal, precision: 16, scale: 3
      add :completed_at, :utc_datetime
      timestamps(type: :utc_datetime)
    end

    create index(:sales, [:station_id, :inserted_at])
    create unique_index(:sales, [:checkout_request_id])

    create table(:payments, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :mpesa_code, :string
      add :method, :string, null: false
      add :amount, :decimal, precision: 12, scale: 2, null: false
      add :phone, :string
      add :payer_name, :string
      add :account_ref, :string
      add :building_account_id,
          references(:building_accounts, type: :binary_id, on_delete: :nilify_all)
      add :sale_id, references(:sales, type: :binary_id, on_delete: :nilify_all)
      add :status, :string, null: false
      add :received_at, :utc_datetime, null: false
      add :recorded_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :matched_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :raw, :map
      timestamps(type: :utc_datetime)
    end

    # The same M-Pesa code is never credited twice.
    create unique_index(:payments, [:mpesa_code], where: "mpesa_code IS NOT NULL")
    create index(:payments, [:status])
    create index(:payments, [:received_at])

    create table(:valve_actions, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :station_id, references(:stations, type: :binary_id, on_delete: :restrict), null: false
      add :meter_id, references(:meters, type: :binary_id, on_delete: :restrict), null: false
      add :action, :string, null: false
      add :reason, :string, null: false
      add :litres, :decimal, precision: 12, scale: 3
      add :requested_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :status, :string, null: false, default: "pending"
      add :attempts, :integer, null: false, default: 0
      add :sent_at, :utc_datetime
      add :confirmed_at, :utc_datetime
      timestamps(type: :utc_datetime)
    end

    create index(:valve_actions, [:meter_id, :inserted_at])

    create table(:alerts, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :kind, :string, null: false
      add :severity, :string, null: false, default: "warning"
      add :station_id, references(:stations, type: :binary_id, on_delete: :delete_all)
      add :meter_id, references(:meters, type: :binary_id, on_delete: :delete_all)
      add :message, :string, null: false
      add :status, :string, null: false, default: "open"
      add :dedupe_key, :string
      add :handled_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :handled_at, :utc_datetime
      timestamps(type: :utc_datetime)
    end

    create index(:alerts, [:status])
    # Only one open alert per problem.
    create unique_index(:alerts, [:dedupe_key], where: "status = 'open'",
             name: :alerts_open_dedupe_index)

    create table(:audit_logs, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :actor_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :action, :string, null: false
      add :entity, :string
      add :entity_id, :binary_id
      add :data, :map, null: false, default: %{}
      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:audit_logs, [:entity, :entity_id])
    create index(:audit_logs, [:inserted_at])

    create table(:messages, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :channel, :string, null: false, default: "sms"
      add :to, :string, null: false
      add :body, :text, null: false
      add :purpose, :string
      add :status, :string, null: false, default: "queued"
      add :provider_ref, :string
      add :error, :string
      add :building_account_id,
          references(:building_accounts, type: :binary_id, on_delete: :nilify_all)
      timestamps(type: :utc_datetime)
    end

    create table(:push_devices, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :token, :string, null: false
      add :platform, :string
      timestamps(type: :utc_datetime)
    end

    create unique_index(:push_devices, [:token])

    create table(:settings, primary_key: false) do
      add :key, :string, primary_key: true
      add :value, :map, null: false
      timestamps(type: :utc_datetime)
    end
  end
end
