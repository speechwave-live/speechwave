defmodule Speechwave.DbBackupTest do
  # Not async: touches the shared deletion log file and application env.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Ecto.Adapters.SQL.Sandbox
  alias Speechwave.{DbBackup, DeletionLog, Repo}

  setup do
    File.rm(DeletionLog.path())

    tmp_dir = Path.join(System.tmp_dir!(), "db_backup_test_#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp_dir)

    original = Application.fetch_env!(:speechwave, DbBackup)

    Application.put_env(:speechwave, DbBackup,
      storage: [
        url: "http://storage.test",
        bucket: "bucket",
        access_key_id: "key",
        secret_access_key: "secret"
      ],
      req_options: [plug: {Req.Test, DbBackup}, retry: false],
      tmp_dir: tmp_dir
    )

    on_exit(fn ->
      Application.put_env(:speechwave, DbBackup, original)
      File.rm_rf(tmp_dir)
    end)

    test_pid = self()

    Req.Test.stub(DbBackup, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(test_pid, {:put, conn.request_path, body})
      Plug.Conn.send_resp(conn, 200, "")
    end)

    {:ok, tmp_dir: tmp_dir}
  end

  # VACUUM INTO cannot run inside a transaction, so run outside the sandbox.
  defp run_now, do: Sandbox.unboxed_run(Repo, fn -> DbBackup.run_now() end)

  # The setup turns retries off so failing uploads fail at once. This leaves the
  # retry choice to DbBackup, without the wait between attempts.
  defp use_production_retries do
    config = Application.fetch_env!(:speechwave, DbBackup)
    req_options = [plug: {Req.Test, DbBackup}, retry_delay: 0]
    Application.put_env(:speechwave, DbBackup, Keyword.put(config, :req_options, req_options))
  end

  defp read_user_ids(sqlite_binary) do
    path = Path.join(System.tmp_dir!(), "uploaded_#{System.unique_integer([:positive])}.db")
    File.write!(path, sqlite_binary)
    {:ok, conn} = Exqlite.Sqlite3.open(path)
    {:ok, stmt} = Exqlite.Sqlite3.prepare(conn, "SELECT user_id FROM deletions")
    {:ok, rows} = Exqlite.Sqlite3.fetch_all(conn, stmt)
    Exqlite.Sqlite3.release(conn, stmt)
    Exqlite.Sqlite3.close(conn)
    File.rm(path)
    List.flatten(rows)
  end

  test "uploads both databases under their own keys" do
    :ok = DeletionLog.record(1, :self)
    run_now()

    assert_received {:put, "/bucket/backup/speechwave.db", main_body}
    assert_received {:put, "/bucket/backup/deletions.db", _}
    assert String.starts_with?(main_body, "SQLite format 3")
  end

  test "the deletions upload is a SQLite file containing the logged ids" do
    :ok = DeletionLog.record(99, :self)

    run_now()

    assert_received {:put, "/bucket/backup/deletions.db", body}
    assert read_user_ids(body) == [99]
  end

  test "a failing upload of one file does not stop the other" do
    :ok = DeletionLog.record(1, :self)
    test_pid = self()

    Req.Test.stub(DbBackup, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(test_pid, {:put, conn.request_path, body})

      if String.ends_with?(conn.request_path, "speechwave.db"),
        do: Plug.Conn.send_resp(conn, 500, "boom"),
        else: Plug.Conn.send_resp(conn, 200, "")
    end)

    log = capture_log(fn -> run_now() end)

    assert log =~ "Backup of backup/speechwave.db failed"
    assert_received {:put, "/bucket/backup/deletions.db", _}
  end

  # Fly suspends the machine between backups, which kills the pooled connection
  # to storage. The first upload after it wakes then fails with "socket closed".
  test "retries an upload whose connection was closed" do
    use_production_retries()
    test_pid = self()

    Req.Test.expect(DbBackup, &Req.Test.transport_error(&1, :closed))

    Req.Test.expect(DbBackup, fn conn ->
      send(test_pid, {:put, conn.request_path})
      Plug.Conn.send_resp(conn, 200, "")
    end)

    log = capture_log(fn -> run_now() end)

    assert_received {:put, "/bucket/backup/speechwave.db"}
    refute log =~ "Backup of backup/speechwave.db failed"
  end

  test "logs an error when the connection keeps closing" do
    use_production_retries()
    Req.Test.stub(DbBackup, &Req.Test.transport_error(&1, :closed))

    log = capture_log(fn -> run_now() end)

    assert log =~ "Backup of backup/speechwave.db failed: socket closed"
  end

  test "scrubs ids older than 30 days before uploading the log" do
    :ok = DeletionLog.record(5, :self, DateTime.add(DateTime.utc_now(), -31 * 24 * 3600, :second))
    :ok = DeletionLog.record(6, :self)

    run_now()

    assert_received {:put, "/bucket/backup/deletions.db", body}
    assert read_user_ids(body) |> Enum.sort() == [6, nil]
  end

  test "removes its temp files", %{tmp_dir: tmp_dir} do
    run_now()
    assert File.ls!(tmp_dir) == []
  end

  test "does not upload deletions.db when there is no log yet" do
    run_now()

    assert_received {:put, "/bucket/backup/speechwave.db", _}
    refute_received {:put, "/bucket/backup/deletions.db", _}
    refute File.exists?(DeletionLog.path())
  end

  describe "the schedule" do
    setup :schedule_setup

    test "waits five minutes after boot, then backs up", %{clock: clock} do
      start_backups(clock)
      refute_receive {:put, _, _}, 50

      advance(clock, minutes: 5)
      assert_receive {:put, "/bucket/backup/speechwave.db", _}
    end

    # While Fly has the machine suspended no timer runs, but the wall clock has
    # moved on when it wakes. Jumping the clock stands in for that.
    test "backs up soon after waking when the last backup is an hour old", %{clock: clock} do
      start_backups(clock)
      advance(clock, minutes: 5)
      assert_receive {:put, "/bucket/backup/speechwave.db", _}

      advance(clock, minutes: 59)
      refute_receive {:put, _, _}, 50

      advance(clock, minutes: 1)
      assert_receive {:put, "/bucket/backup/speechwave.db", _}
    end

    test "tries again five minutes after a failed backup", %{clock: clock} do
      test_pid = self()

      Req.Test.stub(DbBackup, fn conn ->
        send(test_pid, {:put, conn.request_path, nil})
        Plug.Conn.send_resp(conn, 500, "boom")
      end)

      capture_log(fn ->
        start_backups(clock)
        advance(clock, minutes: 5)
        assert_receive {:put, "/bucket/backup/speechwave.db", _}
        refute_receive {:put, _, _}, 50

        advance(clock, minutes: 5)
        assert_receive {:put, "/bucket/backup/speechwave.db", _}
      end)
    end

    test "backs up when a session ends, without waiting for the hour", %{clock: clock} do
      start_backups(clock)

      DbBackup.session_ended()

      assert_receive {:put, "/bucket/backup/speechwave.db", _}
    end

    test "sessions that end during a backup share one further backup", %{clock: clock} do
      test_pid = self()

      Req.Test.stub(DbBackup, fn conn ->
        send(test_pid, {:uploading, self()})

        receive do
          :finish -> Plug.Conn.send_resp(conn, 200, "")
        end
      end)

      start_backups(clock)
      DbBackup.session_ended()
      assert_receive {:uploading, first}

      DbBackup.session_ended()
      DbBackup.session_ended()
      send(first, :finish)

      assert_receive {:uploading, second}
      send(second, :finish)
      refute_receive {:uploading, _}, 50
    end
  end

  defp schedule_setup(context) do
    # The backup runs in its own process here, so that process must reach the
    # HTTP stub, and must use the database outside the sandbox's transaction.
    Req.Test.set_req_test_to_shared(context)
    Sandbox.mode(Repo, :auto)

    on_exit(fn ->
      Sandbox.mode(Repo, :manual)
      Req.Test.set_req_test_to_private(context)
    end)

    # A wall clock, in seconds, that only moves when a test moves it.
    {:ok, clock: :counters.new(1, [])}
  end

  defp start_backups(clock) do
    start_supervised!({DbBackup, check_interval: 5, now: fn -> :counters.get(clock, 1) end})
  end

  defp advance(clock, minutes: minutes), do: :counters.add(clock, 1, minutes * 60)
end
