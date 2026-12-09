# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :speechwave, :scopes,
  user: [
    default: true,
    module: Speechwave.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:user, :id],
    schema_key: :user_id,
    schema_type: :id,
    schema_table: :users,
    test_data_fixture: Speechwave.AccountsFixtures,
    test_setup_helper: :create_and_sign_in_user
  ]

config :speechwave,
  ecto_repos: [Speechwave.Repo],
  generators: [timestamp_type: :utc_datetime]

# Configure the endpoint
config :speechwave, SpeechwaveWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: SpeechwaveWeb.ErrorHTML, json: SpeechwaveWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Speechwave.PubSub,
  live_view: [signing_salt: "dv/y4eob"]

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :speechwave, Speechwave.Mailer, adapter: Swoosh.Adapters.Local

# Applies the Sign-in link cooldown to UserLive.SignIn submissions by email and client IP.
# See docs/specs/2026-06-11-magic-link-auth-throttle-design.md.
config :speechwave, :sign_in_link_cooldown_enabled, true

# Sessions left open (never explicitly stopped) are closed automatically
# after this many hours. See docs/plans/2026-07-15-session-timeout.md.
config :speechwave, :session_timeout_hours, 4

# The age in days at which the reaper deletes Suspicious users (Unconfirmed
# users who are not Admins).
# See docs/specs/2026-10-22-suspicious-user-reaper-design.md.
config :speechwave, :suspicious_user_retention_days, 15

# Where the "Help" nav link points. Overridden in dev.exs to point at the
# local Jekyll preview server instead of the production docs site.
config :speechwave, :docs_url, "https://docs.speechwave.live"

# Backups only run when `storage` is set (from STORAGE_* in runtime.exs).
# `req_options` is merged into the upload request; tests use it to stub HTTP.
config :speechwave, Speechwave.DbBackup,
  storage: nil,
  req_options: [],
  tmp_dir: "/tmp"

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  speechwave: [
    args:
      ~w(js/app.js --bundle --format=esm --splitting --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.1.12",
  speechwave: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__)
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id, :ip, :cooldown_ms, :violation_count, :email_domain]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Params with these names show as "[FILTERED]" in Phoenix's request and
# channel join logs. Setting this replaces Phoenix's default (["password"]),
# so password stays in the list. The Chrome extension sends its API key as a
# channel join param, which Phoenix logs at :info.
config :phoenix, :filter_parameters, ["password", "api_key"]

# Tell Assent to use httpc for TLS when making OAuth requests
config :assent, http_adapter: {Assent.HTTPAdapter.Httpc, []}

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
