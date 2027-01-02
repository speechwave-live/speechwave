defmodule SpeechwaveWeb.E2E.VotingTest do
  @moduledoc """
  Voting when the connection drops, which only a real browser can show. Run with
  `mix test.browser`.

  Freezing the page's LiveView process stands in for a slow network: a tap has
  been sent, but no answer comes back until the process is resumed.
  """
  use SpeechwaveWeb.E2ECase

  import Speechwave.TalksFixtures

  @failed "#vote-failed:not([hidden])"

  setup %{conn: conn} do
    # The test database reuses talk ids, so leave no Place from another test.
    :ok = Supervisor.terminate_child(Speechwave.Supervisor, Speechwave.ParticipantPlaces)
    {:ok, _pid} = Supervisor.restart_child(Speechwave.Supervisor, Speechwave.ParticipantPlaces)

    %{talk: talk} = talk_with_active_session_fixture(user_fixture())
    poll = poll_fixture(talk, %{options: [%{text: "Yes"}, %{text: "No"}]})
    # This test process stands in for the extension's connection.
    Speechwave.CurrentSlides.put(talk.id, 3, self(), poll.id)
    assert Speechwave.Polls.ensure_open_poll(talk.id)

    conn =
      conn
      |> visit("/t/#{talk.slug}")
      |> assert_has("#poll-options")
      # The page ignores taps for 0.6 seconds after the options appear.
      |> tap(fn _ -> Process.sleep(700) end)
      |> click(option("A"))
      |> assert_has(chosen("A"))

    {:ok, conn: conn, talk: talk}
  end

  defp option(letter), do: "#poll-options button:has-text('#{letter}')"
  defp chosen(letter), do: option(letter) <> "[aria-pressed=true]"
  defp waiting(letter), do: option(letter) <> ".phx-click-loading"

  defp disconnect(conn) do
    conn
    |> evaluate("window.liveSocket.disconnect()")
    |> refute_has("[data-phx-main].phx-connected")
  end

  defp reconnect(conn) do
    conn
    |> evaluate("window.liveSocket.connect()")
    |> assert_has("[data-phx-main].phx-connected")
  end

  defp page_process(talk) do
    [place] = Map.values(:sys.get_state(Speechwave.ParticipantPlaces).talks[talk.id])
    [pid] = Map.values(place.conns)
    pid
  end

  test "a vote that never arrived is not marked, and can be tapped again",
       %{conn: conn, talk: talk} do
    page = page_process(talk)
    :sys.suspend(page)

    conn =
      conn
      |> click(option("B"))
      |> assert_has(waiting("B"))
      |> assert_has(chosen("A"))
      |> disconnect()
      |> refute_has(waiting("B"))
      |> assert_has(@failed)
      |> assert_has(chosen("A"))

    # It dies without having read the tap.
    Process.exit(page, :kill)

    conn
    |> reconnect()
    |> assert_has(chosen("A"))
    |> assert_has(@failed)
    |> click(option("B"))
    |> assert_has(chosen("B"))
    |> refute_has(@failed)
  end

  test "a vote that was saved just as the connection dropped is shown as saved",
       %{conn: conn, talk: talk} do
    page = page_process(talk)
    :sys.suspend(page)

    conn =
      conn
      |> click(option("B"))
      |> assert_has(waiting("B"))
      |> disconnect()
      |> assert_has(@failed)

    ref = Process.monitor(page)
    :sys.resume(page)
    assert_receive {:DOWN, ^ref, _, _, _}, 5_000

    conn |> reconnect() |> assert_has(chosen("B")) |> refute_has(@failed)
  end

  test "a tap without a connection asks for another, also after the reconnect", %{conn: conn} do
    conn
    |> disconnect()
    |> click(option("A"))
    |> refute_has(@failed)
    |> click(option("B"))
    |> assert_has(@failed)
    |> reconnect()
    |> assert_has(chosen("A"))
    |> assert_has(@failed)
  end
end
