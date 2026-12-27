defmodule Speechwave.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application
  require Logger

  @impl true
  def start(_type, _args) do
    migrate_on_start()
    # Clear ids older than 30 days from the deletion log (see Speechwave.DeletionLog).
    Speechwave.DeletionLog.scrub_logging_errors()

    children =
      [
        SpeechwaveWeb.Telemetry,
        Speechwave.Repo,
        {DNSCluster, query: Application.get_env(:speechwave, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: Speechwave.PubSub},
        Speechwave.ReactionCooldown,
        Speechwave.ParticipantPlaces,
        Speechwave.CurrentSlides,
        Speechwave.SignInLinkCooldown,
        Speechwave.DataExportCooldown,
        Speechwave.Talks.SessionReaper,
        {Speechwave.Accounts.SuspiciousUserReaper,
         Application.get_env(:speechwave, :suspicious_user_reaper, [])},
        SpeechwaveWeb.Endpoint,
        # After the Endpoint: supervisors stop children in reverse order, and
        # the batcher broadcasts through the Endpoint's configuration, so it
        # must be stopped first.
        Speechwave.ReactionBatcher,
        SpeechwaveWeb.Presence
      ] ++ backup_children()

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Speechwave.Supervisor]

    Supervisor.start_link(children, opts)
  end

  defp migrate_on_start do
    if Application.get_env(:speechwave, :run_migrations_on_start) do
      Speechwave.Release.migrate()
    end
  end

  defp backup_children do
    if Speechwave.DbBackup.configured?(), do: [Speechwave.DbBackup], else: []
  end

  @impl true
  def config_change(changed, _new, removed) do
    SpeechwaveWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
