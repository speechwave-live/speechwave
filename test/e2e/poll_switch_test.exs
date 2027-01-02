defmodule SpeechwaveWeb.E2E.PollSwitchTest do
  @moduledoc """
  The Participant page as a Poll opens and closes, for what only a real browser
  can show: ignored taps, keyboard focus and what a screen reader is told. Run
  with `mix test.browser`.
  """
  use SpeechwaveWeb.E2ECase

  import SpeechwaveWeb.PollCase, only: [report: 2, report: 3, set_up_poll: 1, start_session: 1]

  alias Speechwave.Reactions

  @heart ~s(#emoji-buttons [phx-value-emoji="❤️"])
  @option_a "#poll-options button:nth-child(1)"
  @option_b "#poll-options button:nth-child(2)"

  setup :set_up_poll

  setup ctx do
    session = start_session(ctx.extension)
    report(ctx.extension, 2)

    conn =
      ctx.conn
      |> visit("/t/#{ctx.talk.slug}")
      |> assert_has("[data-phx-main].phx-connected")

    {:ok, conn: conn, session: session}
  end

  defp open_poll(conn, ctx) do
    report(ctx.extension, 3, ctx.poll.id)
    assert_has(conn, "#poll-options")
  end

  defp close_poll(conn, ctx) do
    report(ctx.extension, 4)
    assert_has(conn, "#emoji-buttons")
  end

  # Clicks the button from inside the page, both as soon as it appears and 0.3
  # seconds later, so that a slow test run can't miss the 0.6 seconds.
  defp tap_as_it_appears(conn, selector) do
    evaluate(conn, """
    window.earlyTapsDone = false
    const tap = () => document.querySelector(`#{selector}`).click()
    const observer = new MutationObserver(() => {
      if (!document.querySelector(`#{selector}`)) return
      observer.disconnect()
      tap()
      setTimeout(() => { tap(); window.earlyTapsDone = true }, 300)
    })
    observer.observe(document.body, {childList: true, subtree: true})
    """)
  end

  defp wait_out_tap_guard(conn) do
    Process.sleep(700)
    evaluate(conn, "window.earlyTapsDone !== false", &assert/1)
  end

  # Everything a screen reader is told from here on, in order.
  defp listen(conn) do
    evaluate(conn, """
    window.heard = []
    new MutationObserver(() => {
      const text = document.querySelector("#poll-status").textContent.trim()
      if (text && text !== window.heard.at(-1)) window.heard.push(text)
    }).observe(document.querySelector("#poll-status"), {childList: true, characterData: true, subtree: true})
    """)
  end

  defp assert_heard(conn, expected) do
    conn
    |> assert_has("#poll-status[role=status]", text: List.last(expected), exact: true)
    |> evaluate("window.heard", &assert(&1 == expected))
  end

  defp focus(conn, selector),
    do: evaluate(conn, "document.querySelector(`#{selector}`).focus()")

  defp reconnect(conn) do
    conn
    |> evaluate("window.liveSocket.disconnect()")
    |> refute_has("[data-phx-main].phx-connected")
    |> evaluate("window.liveSocket.connect()")
    |> assert_has("[data-phx-main].phx-connected")
  end

  describe "a tap in the first 0.6 seconds is ignored" do
    test "when the Poll opens", ctx do
      ctx.conn
      |> tap_as_it_appears(@option_b)
      |> open_poll(ctx)
      |> wait_out_tap_guard()
      |> refute_has("#poll-options [aria-pressed=true]")
      |> click(@option_b)
      |> assert_has(@option_b <> "[aria-pressed=true]")
    end

    test "when the Poll closes", ctx do
      conn =
        ctx.conn
        |> open_poll(ctx)
        |> tap_as_it_appears(@heart)
        |> close_poll(ctx)
        |> wait_out_tap_guard()
        |> refute_has("#emoji-buttons.cooling-down")

      assert Reactions.count_reactions(ctx.session.id) == 0

      conn |> click(@heart) |> assert_has(".floating-emoji", text: "❤️")
      assert Reactions.count_reactions(ctx.session.id) == 1
    end

    test "when another Poll takes its place", ctx do
      second = Speechwave.TalksFixtures.poll_fixture(ctx.talk, %{title: "And now?"})
      conn = open_poll(ctx.conn, ctx)
      second_b = "#poll-switch:has-text('And now?') #{@option_b}"

      # The selector is Playwright's, so the page waits for the title itself.
      evaluate(conn, """
      window.earlyTapsDone = false
      new MutationObserver((_changes, observer) => {
        if (!document.querySelector("#poll-title").textContent.includes("And now?")) return
        observer.disconnect()
        document.querySelector("#{@option_b}").click()
        window.earlyTapsDone = true
      }).observe(document.body, {childList: true, characterData: true, subtree: true})
      """)

      report(ctx.extension, 7, second.id)

      conn
      |> assert_has(second_b)
      |> wait_out_tap_guard()
      |> refute_has("#poll-options [aria-pressed=true]")
    end
  end

  describe "keyboard focus" do
    test "moves from an emoji to the question, and from an answer to the emoji", ctx do
      ctx.conn
      |> focus(@heart)
      |> open_poll(ctx)
      |> assert_has("#poll-title:focus")
      |> focus(@option_b)
      |> close_poll(ctx)
      |> assert_has("#emoji-buttons:focus")
    end

    test "moves back to the emoji if it was still on the question", ctx do
      ctx.conn
      |> focus(@heart)
      |> open_poll(ctx)
      |> assert_has("#poll-title:focus")
      |> close_poll(ctx)
      |> assert_has("#emoji-buttons:focus")
    end

    # The browser takes focus away from a disabled button, but that is where the
    # Participant still is.
    test "moves to the question from an emoji that is cooling down", ctx do
      ctx.conn
      |> focus(@heart)
      |> press(@heart, "Enter")
      |> assert_has(@heart <> "[disabled]")
      |> open_poll(ctx)
      |> assert_has("#poll-title:focus")
    end

    test "stays where it is outside the buttons", ctx do
      footer_link = "footer a:focus"

      ctx.conn
      |> evaluate("document.querySelector('footer a').focus()")
      |> open_poll(ctx)
      |> assert_has(footer_link)
      |> close_poll(ctx)
      |> assert_has(footer_link)
    end

    test "isn't taken by someone who had left the buttons", ctx do
      ctx.conn
      |> focus(@heart)
      |> evaluate("document.activeElement.blur()")
      |> open_poll(ctx)
      |> refute_has("#poll-title:focus")
      |> close_poll(ctx)
      |> refute_has("#emoji-buttons:focus")
    end

    test "and the chosen option stay the same through a reconnect", ctx do
      ctx.conn
      |> open_poll(ctx)
      |> wait_out_tap_guard()
      |> click(@option_b)
      |> assert_has(@option_b <> "[aria-pressed=true]")
      |> focus(@option_b)
      |> reconnect()
      |> assert_has(@option_b <> "[aria-pressed=true]")
      |> assert_has(@option_b <> ":focus")
    end
  end

  describe "a screen reader" do
    test "hears the Poll open, the Participant's own Votes, and the Poll close", ctx do
      ctx.conn
      |> listen()
      |> open_poll(ctx)
      |> assert_heard(["Poll open: Which one? Choose from A to B."])
      |> wait_out_tap_guard()
      |> click(@option_b)
      |> assert_heard([
        "Poll open: Which one? Choose from A to B.",
        "Vote saved. You voted B."
      ])
      |> click(@option_a)
      |> assert_has("#poll-status", text: "Vote changed. You voted A.", exact: true)
      |> close_poll(ctx)
      |> assert_has("#poll-closed", text: "Poll closed. You voted A.", exact: true)
      |> open_poll(ctx)
      |> assert_heard([
        "Poll open: Which one? Choose from A to B.",
        "Vote saved. You voted B.",
        "Vote changed. You voted A.",
        "Poll closed. You voted A.",
        "Poll open: Which one? Choose from A to B. You voted A."
      ])
    end

    test "doesn't hear about a Poll again after a reconnect", ctx do
      ctx.conn
      |> open_poll(ctx)
      |> wait_out_tap_guard()
      |> click(@option_b)
      |> assert_has("#poll-status", text: "Vote saved. You voted B.")
      |> listen()
      |> reconnect()
      |> assert_has(@option_b <> "[aria-pressed=true]")
      |> evaluate("window.heard", &assert(&1 == []))
    end

    # Each message has to be put on the page anew, or only the first is heard.
    test "hears every time that a Vote isn't saved", ctx do
      ctx.conn
      |> open_poll(ctx)
      |> wait_out_tap_guard()
      |> evaluate("""
      window.alerts = 0
      new MutationObserver(() => window.alerts++)
        .observe(document.querySelector("#vote-failed"), {childList: true})
      """)
      |> evaluate("window.liveSocket.disconnect()")
      |> refute_has("[data-phx-main].phx-connected")
      |> click(@option_b)
      |> click(@option_b)
      |> assert_has("#vote-failed[role=alert]:not([hidden])", text: "Tap your answer again")
      |> evaluate("window.alerts", &assert(&1 == 2))
    end
  end
end
