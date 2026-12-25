defmodule Speechwave.DbBackup do
  @moduledoc false
  # GenServer that backs up the SQLite databases: the first time five minutes
  # after boot, then whenever the last good backup is an hour old, and as soon
  # as a session ends. A failed backup is tried again five minutes later. Uses
  # SQLite's VACUUM INTO for a live, consistent snapshot, then uploads the file
  # to S3-compatible object storage via Req.
  #
  # Fly suspends the machine soon after the last visitor leaves, and no timer
  # runs while it is suspended. So instead of one timer set for the next backup,
  # a short timer keeps comparing the wall clock with the time the backup is due.
  # An overdue backup then runs within a minute of the machine waking.
  #
  # Registered under its own module name so `run_now/0` can be called from
  # IEx or a Mix task during development without waiting for the timer.
  use GenServer
  require Logger

  alias Ecto.Adapters.SQL
  alias Speechwave.DeletionLog

  @check_interval :timer.minutes(1)

  # In seconds, to match the wall clock.
  @initial_delay 5 * 60
  @interval 60 * 60
  @retry_delay 5 * 60

  @doc "True when backup storage is configured, so the backup process should run."
  def configured?, do: config(:storage) != nil

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Asks for a backup now, because a session has just ended: once its audience
  leaves, Fly may suspend the machine before the next scheduled backup.

  Returns at once. Does nothing when backups are not configured, because a cast
  to a process that isn't running is dropped.
  """
  def session_ended do
    GenServer.cast(__MODULE__, {:session_ended, System.monotonic_time()})
  end

  # Options, used by tests: `:check_interval` (milliseconds between checks) and
  # `:now` (a function returning the wall clock in seconds).
  @impl true
  def init(opts) do
    now = Keyword.get(opts, :now, &wall_clock/0)

    state = %{
      check_interval: Keyword.get(opts, :check_interval, @check_interval),
      now: now,
      due_at: now.() + @initial_delay,
      covers_until: nil
    }

    schedule_check(state)
    {:ok, state}
  end

  @impl true
  def handle_info(:check, state) do
    state = if state.now.() >= state.due_at, do: back_up(state), else: state
    schedule_check(state)
    {:noreply, state}
  end

  @impl true
  def handle_cast({:session_ended, ended_at}, state) do
    # Messages wait while a backup runs. If several sessions end in that time,
    # the first one's backup covers the rest, so they are skipped here.
    # `covers_until` starts as nil: nothing has been backed up since boot.
    if state.covers_until && ended_at < state.covers_until do
      {:noreply, state}
    else
      {:noreply, back_up(state)}
    end
  end

  defp back_up(state) do
    # Both times are taken before the backup, because the copy is as old as its
    # snapshot. `covers_until` uses the monotonic clock, which never goes back.
    started_at = state.now.()
    covers_until = System.monotonic_time()

    case run_now() do
      :ok -> %{state | due_at: started_at + @interval, covers_until: covers_until}
      :error -> %{state | due_at: started_at + @retry_delay}
    end
  end

  defp schedule_check(state), do: Process.send_after(self(), :check, state.check_interval)

  # The operating system's clock, not System.system_time/1: after a jump, such
  # as a wake from suspend, Erlang's own clock only catches up slowly.
  defp wall_clock, do: System.os_time(:second)

  @doc """
  Backs up both databases once, now: `speechwave.db` to `backup/speechwave.db` and
  the deletion log `deletions.db` to `backup/deletions.db`. The two are
  independent, so a failure in one is logged and does not stop the other.
  Old ids are scrubbed from the deletion log first. Returns `:ok`, or `:error`
  if either backup failed.

  Each target is written by a snapshot function that returns `:ok` (upload the
  file), `:skip` (nothing to back up yet) or `{:error, reason}`.
  """
  def run_now do
    Logger.info("[DbBackup] Starting backup")

    # Scrubbing at every backup keeps the 30 day promise even with no deploys or
    # deletions, and keeps unscrubbed ids out of the uploaded copy.
    DeletionLog.scrub_logging_errors()

    results = [
      backup_target("backup/speechwave.db", "speechwave_backup.db", &snapshot_main/1),
      backup_target("backup/deletions.db", "deletions_backup.db", &DeletionLog.snapshot_to/1)
    ]

    if Enum.all?(results, &(&1 == :ok)), do: :ok, else: :error
  end

  defp backup_target(key, filename, snapshot) do
    path = Path.join(tmp_dir(), filename)
    # VACUUM INTO refuses to write over an existing file
    File.rm(path)

    try do
      case snapshot.(path) do
        :ok ->
          upload(path, key)
          Logger.info("[DbBackup] Uploaded #{key}")

        :skip ->
          Logger.info("[DbBackup] No #{key} to back up yet, skipping")

        {:error, reason} ->
          raise "snapshot failed: #{inspect(reason)}"
      end

      :ok
    rescue
      e ->
        Logger.error("[DbBackup] Backup of #{key} failed: #{Exception.message(e)}")
        :error
    after
      File.rm(path)
    end
  end

  # VACUUM INTO creates a consistent, compacted snapshot while the DB is live
  defp snapshot_main(path) do
    escaped = String.replace(path, "'", "''")
    SQL.query!(Speechwave.Repo, "VACUUM INTO '#{escaped}'", [])
    :ok
  end

  defp upload(path, key) do
    storage = Map.new(config(:storage))

    response =
      Req.put!(
        "#{storage.url}/#{storage.bucket}/#{key}",
        [
          body: File.read!(path),
          # Req only retries GET and HEAD by default. Fly suspends the machine
          # between backups, which leaves a dead connection in the pool, so the
          # first upload after it wakes fails with "socket closed". Retrying is
          # safe: the PUT writes the same file to the same key.
          retry: :transient,
          aws_sigv4: [
            access_key_id: storage.access_key_id,
            secret_access_key: storage.secret_access_key,
            region: "auto",
            service: "s3"
          ]
        ] ++ config(:req_options)
      )

    if response.status not in 200..299 do
      raise "storage responded with HTTP #{response.status}"
    end
  end

  defp tmp_dir, do: config(:tmp_dir)

  # Settings come from `config :speechwave, Speechwave.DbBackup` (see config.exs
  # for the keys and runtime.exs for how `storage` is filled in).
  defp config(key), do: Application.fetch_env!(:speechwave, __MODULE__) |> Keyword.fetch!(key)
end
