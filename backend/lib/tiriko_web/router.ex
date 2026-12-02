defmodule TirikoWeb.Router do
  use TirikoWeb, :router

  import TirikoWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {TirikoWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
  end

  pipeline :api do
    plug :accepts, ["json"]
    plug CORSPlug
  end

  pipeline :api_auth do
    plug TirikoWeb.API.AuthPlug
  end

  pipeline :api_owner do
    plug :require_api_role, ~w(owner admin)
  end

  defp require_api_role(conn, roles), do: TirikoWeb.API.AuthPlug.require_role(conn, roles)

  scope "/", TirikoWeb do
    pipe_through :browser
    get "/", PageController, :home
  end

  # Safaricom Daraja callbacks (secret path segment).
  scope "/api/mpesa", TirikoWeb.API do
    pipe_through :api
    post "/c2b/validation/:secret", MpesaController, :c2b_validation
    post "/c2b/confirmation/:secret", MpesaController, :c2b_confirmation
    post "/stk/callback/:secret", MpesaController, :stk_callback
  end

  scope "/api", TirikoWeb.API do
    pipe_through :api
    post "/auth/login", AuthController, :login
    post "/auth/refresh", AuthController, :refresh
    post "/auth/logout", AuthController, :logout
  end

  # Mobile app: owner, attendant, customer.
  scope "/api", TirikoWeb.API do
    pipe_through [:api, :api_auth]
    get "/me", AuthController, :me
    post "/push-devices", AuthController, :register_push
    get "/stations", StationController, :index
    get "/stations/:id", StationController, :show
    get "/buildings/:id", BuildingController, :show
    get "/alerts", AlertController, :index
    patch "/alerts/:id", AlertController, :update
  end

  scope "/api", TirikoWeb.API do
    pipe_through [:api, :api_auth, :api_owner]
    get "/dashboard", DashboardController, :show
    get "/buildings", BuildingController, :index
    post "/buildings/:id/supply", BuildingController, :supply
    post "/buildings/:id/cash", BuildingController, :cash
    post "/buildings/:id/remind", BuildingController, :remind
    get "/payments", MoneyController, :payments
    post "/payments/:id/assign", MoneyController, :assign
    get "/bills", MoneyController, :bills
    get "/reports/monthly", ReportController, :monthly
    get "/meters/:id/series", MeterController, :series
    post "/meters/:id/manual-reading", MeterController, :manual_reading
    post "/meters/:id/valve", MeterController, :valve
    get "/settings", SettingsController, :show
    put "/settings", SettingsController, :update
    post "/tariffs", SettingsController, :create_tariff
  end

  # Web back office (admin and owner).
  scope "/admin", TirikoWeb.Admin do
    pipe_through [:browser, :require_authenticated_user]

    live_session :admin,
      on_mount: [{TirikoWeb.UserAuth, :require_authenticated}, {TirikoWeb.Admin.Hooks, :require_admin}],
      layout: {TirikoWeb.Layouts, :admin} do
      live "/", DashboardLive, :index
      live "/stations", StationLive, :index
      live "/stations/new", StationLive, :new
      live "/stations/:id", StationShowLive, :show
      live "/stations/:id/edit", StationLive, :edit
      live "/meters", MeterLive, :index
      live "/meters/new", MeterLive, :new
      live "/meters/:id/edit", MeterLive, :edit
      live "/meters/:id/replace", MeterLive, :replace
      live "/meters/:id/reading", MeterLive, :reading
      live "/sales-points", SalesPointLive, :index
      live "/sales-points/new", SalesPointLive, :new
      live "/sales-points/:id/edit", SalesPointLive, :edit
      live "/buildings", BuildingLive, :index
      live "/buildings/new", BuildingLive, :new
      live "/buildings/:id/edit", BuildingLive, :edit
      live "/tariffs", TariffLive, :index
      live "/bills", BillLive, :index
      live "/payments", PaymentLive, :index
      live "/alerts", AlertLive, :index
      live "/users", UserAdminLive, :index
      live "/users/new", UserAdminLive, :new
      live "/users/:id/edit", UserAdminLive, :edit
      live "/settings", SettingsLive, :index
      live "/audit", AuditLive, :index
    end

    get "/exports/:kind", ExportController, :show
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:tiriko, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: TirikoWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  ## Authentication routes

  scope "/", TirikoWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [{TirikoWeb.UserAuth, :require_authenticated}] do
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
    end

    post "/users/update-password", UserSessionController, :update_password
  end

  scope "/", TirikoWeb do
    pipe_through [:browser]

    live_session :current_user,
      on_mount: [{TirikoWeb.UserAuth, :mount_current_scope}] do
      live "/users/log-in", UserLive.Login, :new
      live "/users/log-in/:token", UserLive.Confirmation, :new
    end

    post "/users/log-in", UserSessionController, :create
    delete "/users/log-out", UserSessionController, :delete
  end
end
