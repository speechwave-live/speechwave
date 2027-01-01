defmodule Speechwave.RepoTest do
  # Uses its own database file with a real connection pool. The sandbox has one
  # connection, so two writers could never meet there.
  use ExUnit.Case, async: true

  alias Exqlite.Sqlite3
  alias Speechwave.Repo

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp_dir} do
    database = Path.join(tmp_dir, "repo_test.db")

    # Connections that open a new file together race to switch it to WAL mode,
    # and the loser has to reconnect. Production's file is already in WAL mode.
    {:ok, conn} = Sqlite3.open(database)
    :ok = Sqlite3.execute(conn, "PRAGMA journal_mode = WAL")
    :ok = Sqlite3.close(conn)

    # The pool size in fly.toml.
    pool = [pool: DBConnection.ConnectionPool, pool_size: 2]
    repo = start_supervised!({Repo, [name: nil, database: database, log: false] ++ pool})

    %{repo: repo}
  end

  # exqlite before 0.42 failed this. Freeing a query that had run on the waiting
  # writer's connection blocked a whole BEAM scheduler until that writer gave up,
  # 2 seconds later. If the process holding the write lock needed that scheduler
  # to commit, the waiter could only fail with "database is locked". Production
  # has one scheduler, so there the holder always needs it. See issue #91.
  test "a writer waiting for the lock gets it, even if an old query is freed meanwhile",
       %{repo: repo} do
    holder = start_supervised!({Task, fn -> hold_write_lock(repo) end}, id: :holder)
    old_query = start_supervised!({Task, fn -> keep_old_query(repo) end}, id: :old_query)

    # The pool has two connections, so once the holder has one, the old query
    # and then the waiter must both use the other.
    send(holder, {:lock, self()})
    assert_receive :locked
    send(old_query, {:query, self()})
    assert_receive :queried

    waiter =
      Task.async(fn ->
        Repo.put_dynamic_repo(repo)
        Repo.transact(fn -> {:ok, :written} end, mode: :immediate)
      end)

    wait_until_in_sqlite(waiter.pid)

    # The holder commits only once the old query is freed.
    send(old_query, {:free, holder})

    assert {:ok, :written} = Task.await(waiter)
  end

  defp hold_write_lock(repo) do
    use_one_scheduler()
    Repo.put_dynamic_repo(repo)

    receive do
      {:lock, test} ->
        Repo.transact(
          fn ->
            send(test, :locked)

            receive do
              :commit -> {:ok, :committed}
            end
          end,
          mode: :immediate
        )
    end
  end

  defp keep_old_query(repo) do
    use_one_scheduler()
    Repo.put_dynamic_repo(repo)

    # Room enough that the query isn't freed until we ask. The new size applies
    # from the next garbage collection.
    Process.flag(:min_heap_size, 100_000)
    :erlang.garbage_collect()

    receive do
      {:query, test} ->
        Repo.query!("SELECT 1")
        send(test, :queried)
    end

    receive do
      {:free, holder} ->
        :erlang.garbage_collect()
        send(holder, :commit)
    end
  end

  # Puts the calling process on scheduler 1, as if there were no others. The flag
  # is undocumented, but without it the test rarely catches the bug on a machine
  # with many cores.
  defp use_one_scheduler, do: :erlang.process_flag(:scheduler, 1)

  # SQLite gives no signal that a writer has started to wait, so look for the
  # process being inside the call that begins its transaction.
  defp wait_until_in_sqlite(pid) do
    case Process.info(pid, :current_function) do
      {:current_function, {Exqlite.Sqlite3NIF, :execute, 2}} ->
        :ok

      {:current_function, _} ->
        Process.sleep(1)
        wait_until_in_sqlite(pid)

      nil ->
        flunk("the waiting writer finished before it was seen waiting in exqlite")
    end
  end
end
