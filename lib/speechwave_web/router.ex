defmodule SpeechwaveWeb.Router do
  use SpeechwaveWeb, :router

  import SpeechwaveWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {SpeechwaveWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  # ---------------------------------------------------------------------------
  # Public routes — no auth required
  # ---------------------------------------------------------------------------

  scope "/", SpeechwaveWeb do
    pipe_through :browser

    get "/", PageController, :home
    get "/health", PageController, :health
    get "/terms", PageController, :terms
    get "/privacy", PageController, :privacy
    live "/t/:slug", TalkLive
  end

  # ---------------------------------------------------------------------------
  # Authenticated routes — require sign in
  # ---------------------------------------------------------------------------

  scope "/", SpeechwaveWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [{SpeechwaveWeb.UserAuth, :require_authenticated}] do
      live "/dashboard", DashboardLive
      live "/sessions/:id", SessionAnalyticsLive, :show
      live "/sessions/:id/compare/:other_id", SessionAnalyticsLive, :compare
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
    end

    # A controller action, not a LiveView event: deleting the account has to
    # clear the browser's session cookie, which only the plug layer can do.
    delete "/users/account", UserAccountController, :delete

    # Also a controller action: a LiveView cannot send a file download.
    post "/users/settings/export", UserDataExportController, :create
  end

  # ---------------------------------------------------------------------------
  # Admin routes — require is_admin
  # ---------------------------------------------------------------------------

  scope "/admin", SpeechwaveWeb.Admin do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_admin,
      on_mount: [
        {SpeechwaveWeb.UserAuth, :require_authenticated},
        {SpeechwaveWeb.UserAuth, :require_admin}
      ] do
      live "/stats", StatsLive, :index
    end
  end

  # Plain controller routes can't use the live_session's on_mount hooks, so
  # they get the equivalent plugs. Order matters: admin check needs the user.
  scope "/admin", SpeechwaveWeb.Admin do
    pipe_through [:browser, :require_authenticated_user, :require_admin_user]

    get "/consent-export", ConsentExportController, :show
  end

  # ---------------------------------------------------------------------------
  # Auth routes (sign in — no auth required)
  # ---------------------------------------------------------------------------

  scope "/", SpeechwaveWeb do
    pipe_through [:browser]

    live_session :current_user,
      on_mount: [{SpeechwaveWeb.UserAuth, :mount_current_scope}] do
      live "/users/sign-in", UserLive.SignIn, :new
      live "/pricing", PricingLive
    end

    get "/users/sign-in-link/:token", BrowserSessionController, :sign_in_link

    # Temporary alias so sign-in emails sent before the rename still work.
    # Remove after the next release (links expire after 15 minutes).
    get "/users/magic_link/:token", BrowserSessionController, :sign_in_link
    delete "/users/sign-out", BrowserSessionController, :delete

    # DEPRECATED: pre-rename paths, kept so old bookmarks and already-open pages
    # keep working. Remove after a few releases once traffic to them has dried up.
    get "/users/log-in", BrowserSessionController, :legacy_sign_in_redirect
    delete "/users/log-out", BrowserSessionController, :delete
  end

  # OAuth routes — accessible authenticated or not (sign in + connect flows)
  scope "/auth", SpeechwaveWeb do
    pipe_through :browser

    get "/:provider", BrowserSessionController, :oauth_authorize
    get "/:provider/callback", BrowserSessionController, :oauth_callback
  end

  if Application.compile_env(:speechwave, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end

    scope "/dev", SpeechwaveWeb do
      pipe_through :browser
      live_dashboard "/dashboard", metrics: SpeechwaveWeb.Telemetry
      get "/login", DevLoginController, :index
      post "/login", DevLoginController, :create
    end
  end
end
