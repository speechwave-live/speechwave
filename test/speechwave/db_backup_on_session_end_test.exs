defmodule Speechwave.DbBackupOnSessionEndTest do
  # Not async: touches the shared deletion log file and application env.
  use SpeechwaveWeb.ChannelCase, async: false

  @moduletag :capture_log

  import Speechwave.AccountsFixtures
  import Speechwave.DbBackupHelpers
  import Speechwave.TalksFixtures

  alias Speechwave.{DbBackup, DeletionLog, Talks}

  # The main database can't be snapshotted here, because VACUUM INTO refuses to
  # run inside the sandbox's transaction. The deletion log is backed up in the
  # same run and is a separate file, so its upload shows that a backup ran.
  setup context do
    use_fake_storage(System.tmp_dir!())
    share_http_stub(context)
    test_pid = self()

    Req.Test.stub(DbBackup, fn conn ->
      send(test_pid, {:put, conn.request_path})
      Plug.Conn.send_resp(conn, 200, "")
    end)

    File.rm(DeletionLog.path())
    on_exit(fn -> File.rm(DeletionLog.path()) end)
    :ok = DeletionLog.record(1, :self)

    user = user_fixture()
    talk = talk_fixture(user)
    start_supervised!(DbBackup)
    {:ok, user: user, talk: talk}
  end

  test "a backup starts when a speaker stops a session", %{user: user, talk: talk} do
    session = session_fixture(talk)
    {:ok, socket} = connect(SpeechwaveWeb.UserSocket, %{})

    {:ok, _, channel} =
      subscribe_and_join(socket, "reactions:#{talk.slug}", %{"api_key" => user.api_key})

    ref = push(channel, "stop_session", %{"session_id" => session.id})

    assert_reply ref, :ok
    assert_receive {:put, "/bucket/backup/deletions.db"}, 1000
  end

  test "a backup starts when a session expires", %{talk: talk} do
    five_hours_ago = DateTime.utc_now() |> DateTime.add(-5, :hour) |> DateTime.truncate(:second)
    session_fixture(talk, %{started_at: five_hours_ago})

    Talks.close_stale_sessions()

    assert_receive {:put, "/bucket/backup/deletions.db"}, 1000
  end

  test "no backup starts when the sweep finds no expired session", %{talk: talk} do
    session_fixture(talk)

    Talks.close_stale_sessions()

    refute_receive {:put, _}, 100
  end
end
