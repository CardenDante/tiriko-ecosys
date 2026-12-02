defmodule TirikoWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use TirikoWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @admin_nav [
    {"/admin", "hero-home", "Dashboard"},
    {"/admin/stations", "hero-building-office-2", "Stations"},
    {"/admin/meters", "hero-signal", "Meters"},
    {"/admin/sales-points", "hero-beaker", "Sales points"},
    {"/admin/buildings", "hero-home-modern", "Buildings"},
    {"/admin/tariffs", "hero-tag", "Tariffs"},
    {"/admin/bills", "hero-document-text", "Bills"},
    {"/admin/payments", "hero-banknotes", "Payments"},
    {"/admin/alerts", "hero-bell-alert", "Alerts"},
    {"/admin/users", "hero-users", "Users"},
    {"/admin/settings", "hero-cog-6-tooth", "Settings"},
    {"/admin/audit", "hero-clipboard-document-list", "Audit log"}
  ]

  # Back-office layout: sidebar navigation, used by the /admin live_session.
  def admin(assigns) do
    assigns = assign(assigns, :nav, @admin_nav)

    ~H"""
    <div class="min-h-screen flex bg-base-200" data-theme="light">
      <aside class="w-60 shrink-0 bg-white border-r border-base-300 flex flex-col">
        <div class="px-5 py-5 border-b border-base-300">
          <a href="/admin"><img src={~p"/images/tiriko-logo.svg"} alt="Tiriko" class="h-8" /></a>
          <p class="text-[11px] tracking-widest uppercase text-primary font-semibold mt-2">Back office</p>
        </div>
        <nav class="flex-1 py-3">
          <.link
            :for={{path, icon, label} <- @nav}
            navigate={path}
            class="flex items-center gap-3 px-5 py-2 text-sm text-secondary hover:bg-base-200"
          >
            <.icon name={icon} class="size-4 opacity-70" />
            {label}
          </.link>
        </nav>
        <div class="px-5 py-4 border-t border-base-300 text-xs text-secondary/70">
          <div class="font-medium text-secondary">{@current_scope.user.name || @current_scope.user.email}</div>
          <div class="capitalize">{@current_scope.user.role}</div>
          <.link href={~p"/users/settings"} class="link mt-2 inline-block mr-3">Account</.link>
          <.link href={~p"/users/log-out"} method="delete" class="link mt-2 inline-block">Log out</.link>
        </div>
      </aside>
      <main class="flex-1 min-w-0 p-8">
        <.flash_group flash={@flash} />
        {@inner_content}
      </main>
    </div>
    """
  end

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <header class="navbar px-4 sm:px-6 lg:px-8">
      <div class="flex-1">
        <a href="/" class="flex-1 flex w-fit items-center gap-2">
          <img src={~p"/images/logo.svg"} width="36" />
          <span class="text-sm font-semibold">v{Application.spec(:phoenix, :vsn)}</span>
        </a>
      </div>
      <div class="flex-none">
        <ul class="flex px-1 space-x-4 items-center">
          <li>
            <a href="https://phoenixframework.org/" class="btn btn-ghost">Website</a>
          </li>
          <li>
            <a href="https://github.com/phoenixframework/phoenix" class="btn btn-ghost">GitHub</a>
          </li>
          <li>
            <.theme_toggle />
          </li>
          <li>
            <a href="https://phoenix.hexdocs.pm/overview.html" class="btn btn-primary">
              Get Started <span aria-hidden="true">&rarr;</span>
            </a>
          </li>
        </ul>
      </div>
    </header>

    <main class="px-4 py-20 sm:px-6 lg:px-8">
      <div class="mx-auto max-w-2xl space-y-4">
        {render_slot(@inner_block)}
      </div>
    </main>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  See <head> in root.html.heex which applies the theme before page load.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="card relative flex flex-row items-center border-2 border-base-300 bg-base-300 rounded-full">
      <div class="absolute w-1/3 h-full rounded-full border-1 border-base-200 bg-base-100 brightness-200 left-0 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 [[data-theme-source=system]_&]:!left-0 transition-[left]" />

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
      >
        <.icon name="hero-computer-desktop-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
      >
        <.icon name="hero-sun-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
      >
        <.icon name="hero-moon-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>
    </div>
    """
  end
end
