defmodule SpeechwaveWeb.PollResultsTest do
  @moduledoc """
  The Poll results the Chrome extension is sent to draw on a Results slide: to
  which browser, when, and when they are removed again.
  """
  use SpeechwaveWeb.PollCase

  alias Speechwave.Talks

  # Long enough for the second that the server waits when the database is busy.
  @push_timeout 5_000

  defp vote(view, letter), do: view |> element("#poll-options button", letter) |> render_click()

  # The test process gets the messages to every extension it connects. This
  # returns the next results sent to one of them.
  defp receive_results(%{join_ref: join_ref}) do
    assert_receive %Phoenix.Socket.Message{
                     event: "poll_results",
                     join_ref: ^join_ref,
                     payload: payload
                   },
                   @push_timeout

    payload
  end

  # The channel has dealt with everything a report or a Session led to once it
  # answers this, so there is nothing to wait for.
  defp refute_results(%{join_ref: join_ref, channel_pid: pid}) do
    :sys.get_state(pid)
    refute_received %Phoenix.Socket.Message{event: "poll_results", join_ref: ^join_ref}
  end

  setup ctx do
    {:ok, session: start_session(ctx.extension), view: join_talk(ctx.conn, ctx.talk)}
  end

  test "the slide after the Poll slide gets the results", ctx do
    report(ctx.extension, 3, ctx.poll.id)
    vote(ctx.view, "B")
    refute_results(ctx.extension)

    report(ctx.extension, 4)
    results = receive_results(ctx.extension)

    assert %{slide: 4, image: "data:image/svg+xml;base64," <> _} = results
    assert %{left: 6, top: 23, width: 88, height: 72} = results

    assert results.description ==
             ~s(Poll results for "Which one?": A 0% (Postgres\), B 100% (SQLite\). 1 vote.)
  end

  defp show_results(ctx) do
    report(ctx.extension, 3, ctx.poll.id)
    vote(ctx.view, "B")
    report(ctx.extension, 4)
    receive_results(ctx.extension)
  end

  defp image_size(%{image: "data:image/svg+xml;base64," <> encoded}) do
    [_, width, height] =
      Regex.run(~r/width="(\d+)" height="(\d+)"/, Base.decode64!(encoded))

    {String.to_integer(width), String.to_integer(height)}
  end

  test "the image is drawn for the shape of the slide", ctx do
    show_results(ctx)

    # 88% of the width by 72% of the height of a 4:3 slide. Sent again although
    # the slide is the same, because the image has to change.
    report(ctx.extension, 4, nil, 4 / 3)
    {width, height} = ctx.extension |> receive_results() |> image_size()
    assert_in_delta width / height, 1.63, 0.01

    # Taken for 16:9.
    report(ctx.extension, 4, nil, "wide")
    {width, height} = ctx.extension |> receive_results() |> image_size()
    assert_in_delta width / height, 2.17, 0.01
  end

  describe "nothing is sent" do
    test "without any Votes", ctx do
      report(ctx.extension, 3, ctx.poll.id)
      report(ctx.extension, 4)
      refute_results(ctx.extension)
    end

    test "for any other slide", ctx do
      show_results(ctx)

      for slide <- [5, 2, 3, 0] do
        report(ctx.extension, slide)
        refute_results(ctx.extension)
      end
    end

    test "after the Session", ctx do
      report(ctx.extension, 3, ctx.poll.id)
      vote(ctx.view, "B")
      stop_session(ctx.extension, ctx.session)
      report(ctx.extension, 4)
      refute_results(ctx.extension)

      start_session(ctx.extension)
      report(ctx.extension, 4)
      refute_results(ctx.extension)
    end

    test "if the slide after is another Poll's Poll slide", ctx do
      second = poll_fixture(ctx.talk, %{title: "And now?"})
      report(ctx.extension, 3, ctx.poll.id)
      vote(ctx.view, "B")

      report(ctx.extension, 4, second.id)
      assert_poll_open(ctx.view, "And now?")
      refute_results(ctx.extension)
    end
  end

  test "only the browser showing the Results slide gets them", ctx do
    other = connect_extension(ctx.talk, ctx.user)
    report(other, 8)
    show_results(ctx)
    refute_results(other)
  end

  # The one that supports Polls is there too, to show that there were results.
  for version <- [1, 2] do
    test "an extension on version #{version} without support for Polls gets none", ctx do
      old = connect_extension(ctx.talk, ctx.user, %{"api_version" => unquote(version)})
      show_results(ctx)
      report(old, 4)
      refute_results(old)
    end
  end

  test "returning to the Results slide sends them again", ctx do
    results = show_results(ctx)
    report(ctx.extension, 9)
    report(ctx.extension, 4)
    assert receive_results(ctx.extension) == results
  end

  # It may be another tab that reports it, which has nothing drawn yet.
  test "reporting the same slide again sends them again", ctx do
    results = show_results(ctx)
    report(ctx.extension, 4)
    assert receive_results(ctx.extension) == results
    refute_results(ctx.extension)
  end

  describe "while they are showing" do
    setup ctx do
      show_results(ctx)
      {:ok, other: connect_extension(ctx.talk, ctx.user)}
    end

    test "new and changed Votes send them again", ctx do
      report(ctx.other, 3, ctx.poll.id)
      second = join_talk(ctx.conn, ctx.talk)

      vote(second, "A")
      assert %{slide: 4, description: text} = receive_results(ctx.extension)
      assert text =~ "A 50% (Postgres), B 50% (SQLite). 2 votes."

      vote(second, "B")
      assert receive_results(ctx.extension).description =~ "B 100% (SQLite). 2 votes."
    end

    test "nothing is sent if they haven't changed", ctx do
      report(ctx.other, 3, ctx.poll.id)
      report(ctx.other, 8)
      refute_results(ctx.extension)
    end

    test "a message with no image removes them if another Poll opens there", ctx do
      second = poll_fixture(ctx.talk, %{title: "And now?"})
      report(ctx.extension, 4, second.id)
      assert receive_results(ctx.extension) == %{slide: 4, image: nil}

      # Only once.
      report(ctx.extension, 4, second.id)
      refute_results(ctx.extension)
    end

    test "ending the Session leaves them", ctx do
      stop_session(ctx.extension, ctx.session)
      refute_results(ctx.extension)
      report(ctx.extension, 4)
      refute_results(ctx.extension)
    end

    test "replacing or deleting the Session leaves them", ctx do
      start_session(ctx.extension)
      refute_results(ctx.extension)
      {:ok, _} = ctx.session.id |> Talks.get_session!() |> Talks.delete_session()
      report(ctx.extension, 4)
      refute_results(ctx.extension)
    end

    test "losing the connection leaves them, and returning sends them again", ctx do
      disconnect_extension(ctx.extension)
      end_grace_period(ctx.extension)
      refute_received %Phoenix.Socket.Message{event: "poll_results"}

      returned = connect_extension(ctx.talk, ctx.user)
      report(returned, 4)
      assert %{slide: 4, image: "data:image/" <> _} = receive_results(returned)
    end
  end

  @tag :capture_log
  test "a busy database only delays them", ctx do
    report(ctx.extension, 3, ctx.poll.id)
    vote(ctx.view, "B")

    Process.unlink(ctx.extension.channel_pid)
    release = hold_connection()
    ref = ChannelTest.push(ctx.extension, "slide_changed", %{"slide" => 4})
    ChannelTest.assert_reply(ref, :ok, _, 5_000)
    # Waits until the channel has tried to read the results too.
    :sys.get_state(ctx.extension.channel_pid)
    refute_results(ctx.extension)
    release.()

    assert %{slide: 4} = receive_results(ctx.extension)
  end
end
