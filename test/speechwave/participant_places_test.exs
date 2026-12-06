defmodule Speechwave.ParticipantPlacesTest do
  use ExUnit.Case, async: true

  alias Speechwave.ParticipantPlaces

  # Each test starts its own named instance, so tests never share places
  # with each other or with the application's global server.
  defp start_places(grace_ms) do
    name = :"places_test_#{System.unique_integer([:positive])}"
    start_supervised!({ParticipantPlaces, name: name, grace_ms: grace_ms, notify: self()})
    name
  end

  # A throwaway process standing in for a LiveView connection.
  defp conn_pid, do: spawn(fn -> receive do: (:stop -> :ok) end)

  # Ends a connection and waits until the server has handled its :DOWN.
  # The test's own monitor fires once the process is gone; :sys.get_state/1
  # then waits for the server to drain its mailbox, which includes the
  # server's own :DOWN for the same process.
  defp end_conn(pid, server) do
    ref = Process.monitor(pid)
    send(pid, :stop)
    assert_receive {:DOWN, ^ref, :process, ^pid, _}
    :sys.get_state(server)
  end

  test "admits limit participants and turns away the next new key" do
    server = start_places(60_000)

    assert :ok = ParticipantPlaces.claim(1, 2, "a", conn_pid(), server)
    assert :ok = ParticipantPlaces.claim(1, 2, "b", conn_pid(), server)
    assert {:error, :full} = ParticipantPlaces.claim(1, 2, "c", conn_pid(), server)
    assert ParticipantPlaces.count(1, server) == 2
  end

  test "a turned-away claim stores and monitors nothing" do
    server = start_places(60_000)
    assert :ok = ParticipantPlaces.claim(1, 1, "a", conn_pid(), server)
    before = :sys.get_state(server)

    assert {:error, :full} = ParticipantPlaces.claim(1, 1, "b", conn_pid(), server)
    assert :sys.get_state(server) == before
  end

  test "the same key from two connections holds one place" do
    server = start_places(60_000)

    assert :ok = ParticipantPlaces.claim(1, 1, "a", conn_pid(), server)
    assert :ok = ParticipantPlaces.claim(1, 1, "a", conn_pid(), server)
    assert ParticipantPlaces.count(1, server) == 1
  end

  test "ending one of two connections keeps the place" do
    server = start_places(0)
    first = conn_pid()

    :ok = ParticipantPlaces.claim(1, 1, "a", first, server)
    :ok = ParticipantPlaces.claim(1, 1, "a", conn_pid(), server)
    end_conn(first, server)

    assert ParticipantPlaces.count(1, server) == 1
    refute_received {:place_released, _, _}
  end

  test "ending the last connection keeps the place during the grace period" do
    server = start_places(60_000)
    pid = conn_pid()

    :ok = ParticipantPlaces.claim(1, 1, "a", pid, server)
    end_conn(pid, server)

    assert ParticipantPlaces.count(1, server) == 1
    refute_received {:place_released, _, _}
  end

  test "the place is released after the grace period" do
    server = start_places(10)
    pid = conn_pid()

    :ok = ParticipantPlaces.claim(1, 1, "a", pid, server)
    end_conn(pid, server)

    assert_receive {:place_released, 1, "a"}
    assert ParticipantPlaces.count(1, server) == 0
    # The empty talk entry is removed too.
    assert :sys.get_state(server).talks == %{}
  end

  test "after a release a new key can claim" do
    server = start_places(10)
    pid = conn_pid()

    :ok = ParticipantPlaces.claim(1, 1, "a", pid, server)
    end_conn(pid, server)
    assert_receive {:place_released, 1, "a"}

    assert :ok = ParticipantPlaces.claim(1, 1, "b", conn_pid(), server)
  end

  test "a reconnect inside the grace period keeps the place" do
    server = start_places(60_000)
    pid = conn_pid()

    :ok = ParticipantPlaces.claim(1, 1, "a", pid, server)
    end_conn(pid, server)

    assert :ok = ParticipantPlaces.claim(1, 1, "a", conn_pid(), server)
    assert {:error, :full} = ParticipantPlaces.claim(1, 1, "b", conn_pid(), server)
  end

  test "a stale release timer does not free a reclaimed place" do
    # A long grace period so the real timer never fires during the test. The
    # stale timer message is sent by hand instead, which is exactly what
    # arrives when a timer fires just before a reconnect cancels it.
    server = start_places(60_000)
    pid = conn_pid()

    :ok = ParticipantPlaces.claim(1, 1, "a", pid, server)
    end_conn(pid, server)
    %{release: {old_ref, _timer}} = :sys.get_state(server).talks[1]["a"]

    :ok = ParticipantPlaces.claim(1, 1, "a", conn_pid(), server)
    send(server, {:release, 1, "a", old_ref})
    :sys.get_state(server)

    assert ParticipantPlaces.count(1, server) == 1
    refute_received {:place_released, _, _}
  end

  test "places in different talks are counted separately" do
    server = start_places(60_000)

    :ok = ParticipantPlaces.claim(1, 1, "a", conn_pid(), server)
    assert :ok = ParticipantPlaces.claim(2, 1, "a", conn_pid(), server)
    assert ParticipantPlaces.count(1, server) == 1
    assert ParticipantPlaces.count(2, server) == 1
  end

  test "a stray message does not clear places" do
    server = start_places(60_000)
    :ok = ParticipantPlaces.claim(1, 2, "a", conn_pid(), server)

    send(server, :unexpected)
    :sys.get_state(server)

    assert ParticipantPlaces.count(1, server) == 1
  end

  test "format_status hides audience ids from crash reports" do
    server = start_places(60_000)
    pid = conn_pid()
    :ok = ParticipantPlaces.claim(1, 2, "secret-audience-id", pid, server)
    state = :sys.get_state(server)

    status =
      ParticipantPlaces.format_status(%{
        state: state,
        message: {:claim, 1, 2, "secret-audience-id", pid},
        reason: :boom,
        log: []
      })

    refute inspect(status) =~ "secret-audience-id"
    # Still useful for debugging: how many places each talk holds.
    assert status.state.places_per_talk == %{1 => 1}
  end

  test "unlimited admits any number of keys and tracks nothing" do
    server = start_places(60_000)

    for key <- ~w(a b c d e) do
      assert :ok = ParticipantPlaces.claim(1, :unlimited, key, conn_pid(), server)
    end

    assert ParticipantPlaces.count(1, server) == 0
    assert :sys.get_state(server).monitors == %{}
  end
end
