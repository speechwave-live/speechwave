defmodule SpeechwaveWeb.NewVotesTest do
  @moduledoc """
  The ✨ that tell the room people are voting: one for each Participant's first
  Vote in a Poll, on the other phones and in the Chrome extension.
  """
  use SpeechwaveWeb.PollCase

  alias Speechwave.ReactionBatcher
  alias Speechwave.Reactions

  # The default of 100 ms is too short when test partitions share the computer.
  @push_timeout 1_000

  setup ctx do
    # The batcher is shared, so ✨ left pending by an earlier test would join
    # this test's batches.
    :ok = ReactionBatcher.flush()
    session = start_session(ctx.extension)
    report(ctx.extension, 3, ctx.poll.id)
    {:ok, session: session}
  end

  defp vote(view, letter), do: view |> element("#poll-options button", letter) |> render_click()

  test "a first Vote sends one ✨ to the extension and the phones", ctx do
    watcher = join_talk(ctx.conn, ctx.talk)
    ctx.conn |> join_talk(ctx.talk) |> vote("B")
    :ok = ReactionBatcher.flush()

    # The whole message, so it can't say anything about the Poll, the option or
    # the Participant.
    ChannelTest.assert_push("new_votes", payload, @push_timeout)
    assert payload == %{emoji: "✨", count: 1}
    assert_push_event(watcher, "reactions_batch", %{emojis: ["✨"]}, @push_timeout)
  end

  test "only a Participant's first Vote in the Poll sends one", ctx do
    browser = Ecto.UUID.generate()
    watcher = join_talk(ctx.conn, ctx.talk)
    view = join_talk(ctx.conn, ctx.talk, browser)
    vote(view, "B")
    :ok = ReactionBatcher.flush()
    ChannelTest.assert_push("new_votes", %{count: 1}, @push_timeout)
    assert_push_event(watcher, "reactions_batch", %{emojis: ["✨"]}, @push_timeout)

    # The same answer, another one, and another after the Poll has reopened, in a
    # new tab.
    vote(view, "B")
    vote(view, "A")
    report(ctx.extension, 4)
    report(ctx.extension, 3, ctx.poll.id)
    vote(view, "B")
    ctx.conn |> join_talk(ctx.talk, browser) |> vote("A")
    :ok = ReactionBatcher.flush()

    ChannelTest.refute_push("new_votes", _)
    refute_push_event(watcher, "reactions_batch", _, 0)
  end

  test "the next Session's first Vote sends one again", ctx do
    view = join_talk(ctx.conn, ctx.talk)
    vote(view, "B")
    :ok = ReactionBatcher.flush()
    ChannelTest.assert_push("new_votes", %{count: 1}, @push_timeout)

    start_session(ctx.extension)
    vote(view, "B")
    :ok = ReactionBatcher.flush()
    ChannelTest.assert_push("new_votes", %{count: 1}, @push_timeout)
  end

  test "a Vote that isn't accepted sends none", ctx do
    view = join_talk(ctx.conn, ctx.talk)
    render_click(view, "vote", %{"option-id" => "0"})
    :ok = ReactionBatcher.flush()
    ChannelTest.refute_push("new_votes", _)
  end

  test "✨ is never counted as a Reaction", ctx do
    ctx.conn |> join_talk(ctx.talk) |> vote("B")
    :ok = ReactionBatcher.flush()
    ChannelTest.assert_push("new_votes", _, @push_timeout)
    assert Reactions.count_reactions(ctx.session.id) == 0
    ChannelTest.refute_push("new_reaction", _)
  end

  describe "on the phones" do
    test "there is no emoji stream beside typed answers", ctx do
      view = join_talk(ctx.conn, ctx.talk)
      assert_poll_open(view)
      refute has_element?(view, "#emoji-stream")
    end

    test "the emoji stream stays above options that are letters only", ctx do
      letters =
        poll_fixture(ctx.talk, %{title: "Letters?", options: [%{text: nil}, %{text: nil}]})

      report(ctx.extension, 7, letters.id)
      view = join_talk(ctx.conn, ctx.talk)
      assert_poll_open(view, "Letters?")
      assert has_element?(view, "#emoji-stream")

      # Voters see their own ✨ too, as they do their own Reactions.
      vote(view, "A")
      :ok = ReactionBatcher.flush()
      assert_push_event(view, "reactions_batch", %{emojis: ["✨"]}, @push_timeout)
    end
  end

  # The test process gets what is sent to every extension it connects, so the
  # one that supports Polls leaves first.
  for version <- [1, 2] do
    test "an extension on version #{version} without support for Polls gets none", ctx do
      disconnect_extension(ctx.extension)
      connect_extension(ctx.talk, ctx.user, %{"api_version" => unquote(version)})

      watcher = join_talk(ctx.conn, ctx.talk)
      ctx.conn |> join_talk(ctx.talk) |> vote("B")
      :ok = ReactionBatcher.flush()

      assert_push_event(watcher, "reactions_batch", %{emojis: ["✨"]}, @push_timeout)
      ChannelTest.refute_push("new_votes", _)
    end
  end
end
