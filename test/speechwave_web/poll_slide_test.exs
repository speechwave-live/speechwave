defmodule SpeechwaveWeb.PollSlideTest do
  @moduledoc """
  Which slide counts as the Poll slide when a title is on several, and what
  happens to an open Poll when the connection, the server or the Session doesn't
  last.
  """
  use SpeechwaveWeb.PollCase

  alias Speechwave.Repo
  alias Speechwave.Talks

  defp vote(view), do: view |> element("#poll-options button:nth-child(2)") |> render_click()

  defp push_report(channel, slide, poll_id),
    do: ChannelTest.push(channel, "slide_changed", %{"slide" => slide, "poll_id" => poll_id})

  defp assert_voted(view), do: assert(has_element?(view, "#poll-hint", "You voted B."))

  describe "a title on several slides" do
    setup ctx do
      start_session(ctx.extension)
      {:ok, view: join_talk(ctx.conn, ctx.talk)}
    end

    test "until there is a Vote, a later match takes over", ctx do
      report(ctx.extension, 2, ctx.poll.id)
      assert_poll_open(ctx.view)
      report(ctx.extension, 3)
      assert_emoji(ctx.view)

      report(ctx.extension, 12, ctx.poll.id)
      assert_poll_open(ctx.view)
      vote(ctx.view)
      assert_voted(ctx.view)

      # Shown without a match, so that only the slide number can open it.
      report(ctx.extension, 2)
      assert_emoji(ctx.view)
      report(ctx.extension, 12)
      assert_poll_open(ctx.view)
    end

    test "the slide directly after the Poll slide never takes over", ctx do
      report(ctx.extension, 2, ctx.poll.id)
      report(ctx.extension, 3, ctx.poll.id)
      assert_emoji(ctx.view)

      # Slide 12 is the Poll slide now, so 13 is the Results slide, not 3.
      report(ctx.extension, 12, ctx.poll.id)
      report(ctx.extension, 13, ctx.poll.id)
      assert_emoji(ctx.view)
      report(ctx.extension, 3, ctx.poll.id)
      assert_poll_open(ctx.view)
    end

    test "after the first Vote, no other slide takes over", ctx do
      report(ctx.extension, 2, ctx.poll.id)
      vote(ctx.view)

      report(ctx.extension, 12, ctx.poll.id)
      assert_emoji(ctx.view)

      report(ctx.extension, 2, ctx.poll.id)
      assert_poll_open(ctx.view)
      assert_voted(ctx.view)
    end

    test "the next Session finds its Poll slide afresh", ctx do
      report(ctx.extension, 2, ctx.poll.id)
      vote(ctx.view)

      start_session(ctx.extension)
      report(ctx.extension, 12, ctx.poll.id)
      assert_poll_open(ctx.view)
    end
  end

  describe "a Session ending" do
    setup ctx do
      session = start_session(ctx.extension)
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 3, ctx.poll.id)
      assert_poll_open(view)
      {:ok, session: session, view: view}
    end

    test "by expiring closes the Poll", ctx do
      long_ago = DateTime.add(DateTime.utc_now(:second), -5, :hour)
      ctx.session |> Ecto.Changeset.change(started_at: long_ago) |> Repo.update!()

      :ok = GenServer.call(Talks.SessionReaper, :sweep_now)
      assert_emoji(ctx.view)
    end

    test "by being deleted closes the Poll", ctx do
      {:ok, _} = Talks.delete_session(ctx.session)
      assert_emoji(ctx.view)
    end

    test "along with its Talk closes the Poll", ctx do
      {:ok, _} = Talks.delete_talk(ctx.talk)
      assert_emoji(ctx.view)
    end

    test "outside the extension closes the Poll", ctx do
      {:ok, _} = Talks.stop_session(ctx.session)
      assert_emoji(ctx.view)
    end

    test "by being replaced closes its Poll and opens the new Session's, without Votes", ctx do
      vote(ctx.view)
      assert_voted(ctx.view)

      start_session(ctx.extension)
      assert_poll_open(ctx.view)
      refute has_element?(ctx.view, "#poll-hint", "You voted")
    end

    test "leaves the Poll open if it's an earlier Session that is deleted", ctx do
      start_session(ctx.extension)
      {:ok, _} = ctx.session.id |> Talks.get_session!() |> Talks.delete_session()
      assert_poll_open(ctx.view)
    end

    test "keeps the slide, so that a Session started from another browser opens the Poll", ctx do
      stop_session(ctx.extension, ctx.session)
      assert_emoji(ctx.view)

      ctx.talk |> connect_extension(ctx.user) |> start_session()
      assert_poll_open(ctx.view)
    end
  end

  describe "the extension disconnecting" do
    setup ctx do
      session = start_session(ctx.extension)
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 3, ctx.poll.id)
      disconnect_extension(ctx.extension)
      {:ok, session: session, view: view}
    end

    test "leaves the Poll open for a while, and then closes it", ctx do
      assert_poll_open(ctx.view)
      vote(ctx.view)
      assert_voted(ctx.view)
      ctx.conn |> join_talk(ctx.talk) |> assert_poll_open()

      end_grace_period(ctx.extension)
      assert_emoji(ctx.view)
      ctx.conn |> join_talk(ctx.talk) |> assert_emoji()
    end

    test "changes nothing if it returns to the same slide in time", ctx do
      vote(ctx.view)
      ctx.talk |> connect_extension(ctx.user) |> report(3, ctx.poll.id)

      end_grace_period(ctx.extension)
      assert_poll_open(ctx.view)
      assert_voted(ctx.view)
    end

    test "closes the Poll at once if it returns to another slide", ctx do
      ctx.talk |> connect_extension(ctx.user) |> report(4)
      assert_emoji(ctx.view)
    end

    test "doesn't hold the Poll open when the Session ends", ctx do
      ctx.talk |> connect_extension(ctx.user) |> stop_session(ctx.session)
      assert_emoji(ctx.view)
    end

    test "for longer than that lets the Poll reopen with its Votes", ctx do
      vote(ctx.view)
      end_grace_period(ctx.extension)
      assert_emoji(ctx.view)

      ctx.talk |> connect_extension(ctx.user) |> report(3, ctx.poll.id)
      assert_poll_open(ctx.view)
      assert_voted(ctx.view)
    end
  end

  describe "two browsers presenting" do
    setup ctx do
      start_session(ctx.extension)
      {:ok, view: join_talk(ctx.conn, ctx.talk), other: connect_extension(ctx.talk, ctx.user)}
    end

    test "the latest report decides", ctx do
      report(ctx.extension, 3, ctx.poll.id)
      assert_poll_open(ctx.view)
      report(ctx.other, 8)
      assert_emoji(ctx.view)
      report(ctx.extension, 3, ctx.poll.id)
      assert_poll_open(ctx.view)
    end

    # Each browser has its own process on the server, so without care the older
    # report's news could reach phones last. This can't force that order, but it
    # is likely to happen in this many rounds.
    test "reporting at the same moment leaves phones with the right Poll", ctx do
      for _ <- 1..100 do
        refs = [
          push_report(ctx.extension, 3, ctx.poll.id),
          push_report(ctx.other, 8, nil)
        ]

        for ref <- refs, do: ChannelTest.assert_reply(ref, :ok, _, 1_000)

        if Speechwave.Polls.get_open_poll(ctx.talk.id),
          do: assert_poll_open(ctx.view),
          else: assert_emoji(ctx.view)
      end
    end

    test "the one that didn't report last can disconnect without closing the Poll", ctx do
      report(ctx.other, 8)
      report(ctx.extension, 3, ctx.poll.id)

      disconnect_extension(ctx.other)
      end_grace_period(ctx.other)
      assert_poll_open(ctx.view)
    end
  end

  # Only what is in memory is lost. The Votes and the Poll slide are saved.
  test "after a server restart, the Poll reopens with its Votes", ctx do
    start_session(ctx.extension)
    browser = Ecto.UUID.generate()
    report(ctx.extension, 3, ctx.poll.id)
    ctx.conn |> join_talk(ctx.talk, browser) |> vote()

    disconnect_extension(ctx.extension)
    :ok = Supervisor.terminate_child(Speechwave.Supervisor, Speechwave.CurrentSlides)
    {:ok, _pid} = Supervisor.restart_child(Speechwave.Supervisor, Speechwave.CurrentSlides)
    view = join_talk(ctx.conn, ctx.talk, browser)
    assert_emoji(view)

    # Without a match, so that only the saved slide number can open it.
    ctx.talk |> connect_extension(ctx.user) |> report(3)
    assert_poll_open(view)
    assert_voted(view)
  end

  test "deleting the Speaker's account closes the Poll", ctx do
    start_session(ctx.extension)
    view = join_talk(ctx.conn, ctx.talk)
    report(ctx.extension, 3, ctx.poll.id)
    assert_poll_open(view)

    {:ok, _} = Speechwave.Accounts.delete_account(ctx.user, ctx.user.email)
    assert_emoji(view)
  end
end
