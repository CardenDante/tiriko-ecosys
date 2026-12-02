# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :tiriko, :scopes,
  user: [
    default: true,
    module: Tiriko.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:user, :id],
    schema_key: :user_id,
    schema_type: :binary_id,
    schema_table: :users,
    test_data_fixture: Tiriko.AccountsFixtures,
    test_setup_helper: :register_and_log_in_user
  ]

config :tiriko,
  ecto_repos: [Tiriko.Repo],
  generators: [timestamp_type: :utc_datetime, binary_id: true]

# Configure the endpoint
config :tiriko, TirikoWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: TirikoWeb.ErrorHTML, json: TirikoWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Tiriko.PubSub,
  live_view: [signing_salt: "5afv1gZn"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :tiriko, Tiriko.Mailer, adapter: Swoosh.Adapters.Local

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  tiriko: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.3",
  tiriko: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Background jobs (Oban on PostgreSQL). Times are UTC: Nairobi is UTC+3.
config :tiriko, Oban,
  engine: Oban.Engines.Basic,
  repo: Tiriko.Repo,
  queues: [default: 10, devices: 10, messages: 5, billing: 2],
  plugins: [
    {Oban.Plugins.Pruner, max_age: 60 * 60 * 24 * 30},
    {Oban.Plugins.Lifeline, rescue_after: :timer.minutes(30)},
    {Oban.Plugins.Cron,
     crontab: [
       # every 5 minutes: controllers offline, borehole not pumping
       {"*/5 * * * *", Tiriko.Workers.HealthCheck},
       # 1st of month 06:00 Nairobi: last month's building bills
       {"0 3 1 * *", Tiriko.Workers.MonthlyBilling},
       # daily 07:00 Nairobi: late penalties, overdue warnings and shut-offs
       {"0 4 * * *", Tiriko.Workers.DailySupplyControl},
       # daily 06:30 Nairobi: yesterday's losses per station
       {"30 3 * * *", Tiriko.Workers.DailyLossCheck}
     ]}
  ]

config :tiriko, :mqtt, enabled: false
config :tiriko, :sms_adapter, Tiriko.Messaging.LogAdapter
config :tiriko, :mpesa, env: "sandbox", callback_secret: "dev-callback-secret"

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
