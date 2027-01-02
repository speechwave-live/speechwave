defmodule SpeechwaveWeb.PollSwitchTest do
  @moduledoc """
  What the Participant page says as a Poll opens and closes. Ignored taps and
  keyboard focus need a real browser: see `test/e2e/poll_switch_test.exs`.
  """
  use SpeechwaveWeb.PollCase

  setup ctx do
    session = start_session(ctx.extension)
    {:ok, session: session, browser: Ecto.UUID.generate()}
  end

  defp vote(view, letter), do: view |> element("#poll-options button", letter) |> render_click()

  defp assert_said(view, text),
    do: assert(has_element?(view, "#poll-status[role=status]", ~r/^\s*#{Regex.escape(text)}\s*$/))

  defp assert_notice(view, text),
    do: assert(has_element?(view, "#poll-closed", ~r/^\s*#{Regex.escape(text)}\s*$/))

  describe "when the Poll closes" do
    test "the Participant's own Vote is shown for a while", ctx do
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 3, ctx.poll.id)
      vote(view, "B")
      refute has_element?(view, "#poll-closed")

      report(ctx.extension, 4)
      assert_emoji(view)
      assert_notice(view, "Poll closed. You voted B.")
      assert_said(view, "Poll closed. You voted B.")

      # What the page's own timer does after 6 seconds.
      send(view.pid, :hide_poll_closed)
      refute has_element?(view, "#poll-closed")
      assert_said(view, "")
      assert_emoji(view)
    end

    test "someone who didn't vote is only told that it closed", ctx do
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 3, ctx.poll.id)
      ctx.conn |> join_talk(ctx.talk) |> vote("A")
      assert_said(view, "Poll open: Which one? Choose from A to B.")

      stop_session(ctx.extension, ctx.session)
      assert_notice(view, "Poll closed")
      assert_said(view, "Poll closed")
    end

    test "later slides don't bring the message back", ctx do
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 3, ctx.poll.id)
      report(ctx.extension, 4)
      send(view.pid, :hide_poll_closed)
      report(ctx.extension, 5)
      refute has_element?(view, "#poll-closed")
    end

    test "and another opens, only the new one is announced", ctx do
      second = poll_fixture(ctx.talk, %{title: "And now?"})
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 3, ctx.poll.id)
      report(ctx.extension, 7, second.id)
      assert_said(view, "Poll open: And now? Choose from A to D.")
      refute has_element?(view, "#poll-closed")
    end
  end

  test "slides without a Poll say nothing", ctx do
    view = join_talk(ctx.conn, ctx.talk)
    report(ctx.extension, 2)
    assert_said(view, "")
    refute has_element?(view, "#poll-closed")
  end

  test "opening the page during a Poll announces it, with an earlier Vote", ctx do
    report(ctx.extension, 3, ctx.poll.id)
    ctx.conn |> join_talk(ctx.talk, ctx.browser) |> vote("B")

    ctx.conn
    |> join_talk(ctx.talk, ctx.browser)
    |> assert_said("Poll open: Which one? Choose from A to B. You voted B.")
  end

  test "tapping the chosen option again says nothing new", ctx do
    report(ctx.extension, 3, ctx.poll.id)
    view = join_talk(ctx.conn, ctx.talk)
    vote(view, "B")
    vote(view, "B")
    assert_said(view, "Vote saved. You voted B.")
  end

  test "the next Vote after one that wasn't saved is announced", ctx do
    report(ctx.extension, 3, ctx.poll.id)
    view = join_talk(ctx.conn, ctx.talk)
    vote(view, "B")

    release = hold_connection()
    vote(view, "A")
    release.()
    assert_push_event(view, "vote_failed", %{})
    assert_said(view, "")

    vote(view, "B")
    assert_said(view, "Vote saved. You voted B.")
  end

  describe "a page that reconnects during a Poll" do
    setup ctx do
      report(ctx.extension, 3, ctx.poll.id)
      view = join_talk(ctx.conn, ctx.talk, ctx.browser)
      vote(view, "B")
      {:ok, view, _html} = live(ctx.conn, "/t/#{ctx.talk.slug}")
      {:ok, view: view}
    end

    defp option_id(view, letter) do
      view
      |> element("#poll-options button", letter)
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.attribute("phx-value-option-id")
      |> hd()
    end

    defp poll_id(view) do
      view
      |> element("#poll-switch")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.attribute("data-poll-id")
      |> hd()
    end

    test "shows the Poll before the browser has sent its id", ctx do
      assert_poll_open(ctx.view)
    end

    test "is told nothing if it already showed that Poll", ctx do
      params = %{"id" => ctx.browser, "shown_poll" => poll_id(ctx.view)}
      render_hook(ctx.view, "participant_key", params)
      assert has_element?(ctx.view, "button[aria-pressed=true]", "B")
      assert_said(ctx.view, "")
    end

    test "is told of a Poll that opened in the meantime", ctx do
      params = %{"id" => ctx.browser, "shown_poll" => "0"}
      render_hook(ctx.view, "participant_key", params)
      assert_said(ctx.view, "Poll open: Which one? Choose from A to B. You voted B.")
    end

    # As after a server restart, when the phone is back before the extension.
    test "is told when that Poll reopens later", ctx do
      shown_poll = poll_id(ctx.view)
      report(ctx.extension, 4)
      {:ok, view, _html} = live(ctx.conn, "/t/#{ctx.talk.slug}")
      render_hook(view, "participant_key", %{"id" => ctx.browser, "shown_poll" => shown_poll})
      assert_emoji(view)

      report(ctx.extension, 3, ctx.poll.id)
      assert_said(view, "Poll open: Which one? Choose from A to B. You voted B.")
    end

    test "is told that a Vote was saved after all", ctx do
      params = %{
        "id" => ctx.browser,
        "shown_poll" => poll_id(ctx.view),
        "unsaved_vote" => option_id(ctx.view, "B")
      }

      render_hook(ctx.view, "participant_key", params)
      assert_said(ctx.view, "Vote saved. You voted B.")
    end
  end

  test "someone turned away doesn't see the Poll", ctx do
    limit = Speechwave.Plans.limit(:participant_limit, :free)

    for n <- 1..limit,
        do: :ok = Speechwave.ParticipantPlaces.claim(ctx.talk.id, limit, "key-#{n}", self())

    report(ctx.extension, 3, ctx.poll.id)
    view = join_talk(ctx.conn, ctx.talk)
    assert has_element?(view, "#talk-full")
    refute has_element?(view, "#poll-title")
    refute has_element?(view, "#poll-closed")
  end
end
