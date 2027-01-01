defmodule SpeechwaveWeb.PollOpeningTest do
  @moduledoc """
  Follows a Poll the whole way through the server: the Chrome extension reports
  slides on the reaction channel, and Participant pages switch between the emoji
  and the Poll.
  """
  use SpeechwaveWeb.ConnCase

  import Phoenix.LiveViewTest
  import Speechwave.AccountsFixtures
  import Speechwave.DataCase, only: [hold_connection: 0]
  import Speechwave.TalksFixtures

  # Not imported: several of its names clash with Plug.Conn and LiveViewTest.
  alias Phoenix.ChannelTest
  alias Speechwave.Accounts.Scope
  alias Speechwave.Polls.SessionPoll
  alias Speechwave.Repo
  alias Speechwave.Talks
  require ChannelTest

  # SQLite hands out the same talk ids again after each test's rollback, so a
  # slide or Place left by the previous test could be taken for this one's.
  setup do
    for server <- [Speechwave.CurrentSlides, Speechwave.ParticipantPlaces] do
      :ok = Supervisor.terminate_child(Speechwave.Supervisor, server)
      {:ok, _pid} = Supervisor.restart_child(Speechwave.Supervisor, server)
    end

    user = user_fixture()
    slug = "polls-#{System.unique_integer([:positive])}"
    talk = talk_fixture(user, %{title: "Databases", slug: slug})

    poll =
      poll_fixture(talk, %{title: "Which one?", options: [%{text: "Postgres"}, %{text: "SQLite"}]})

    {:ok, user: user, talk: talk, poll: poll, extension: connect_extension(talk, user)}
  end

  defp connect_extension(talk, user) do
    {:ok, _, channel} =
      SpeechwaveWeb.UserSocket
      |> ChannelTest.socket(nil, %{})
      |> ChannelTest.subscribe_and_join("reactions:#{talk.slug}", %{
        "api_key" => user.api_key,
        "api_version" => 2,
        "supports" => ["polls"]
      })

    channel
  end

  defp report(channel, slide, poll_id \\ nil, aspect \\ 1.78) do
    payload = %{"slide" => slide, "poll_id" => poll_id, "slide_aspect" => aspect}
    ref = ChannelTest.push(channel, "slide_changed", payload)
    ChannelTest.assert_reply(ref, :ok)
  end

  defp start_session(channel) do
    ref = ChannelTest.push(channel, "start_session", %{})
    ChannelTest.assert_reply(ref, :ok, %{session_id: id})
    Talks.get_session!(id)
  end

  defp stop_session(channel, session) do
    ref = ChannelTest.push(channel, "stop_session", %{"session_id" => session.id})
    ChannelTest.assert_reply(ref, :ok)
  end

  # Opens the Participant page and claims a Place, as a real browser does.
  defp join_talk(conn, talk) do
    {:ok, view, _html} = live(conn, "/t/#{talk.slug}")
    render_hook(view, "participant_key", %{"id" => Ecto.UUID.generate()})
    view
  end

  defp assert_poll_open(view, title \\ "Which one?") do
    assert has_element?(view, "h1#poll-title", title)
    refute has_element?(view, "#emoji-buttons")
  end

  defp assert_emoji(view) do
    assert has_element?(view, "#emoji-buttons")
    refute has_element?(view, "#poll-options")
  end

  describe "opening and closing" do
    test "a Poll opens on its slide, closes when the Speaker moves on, and reopens", ctx do
      start_session(ctx.extension)
      view = join_talk(ctx.conn, ctx.talk)
      assert_emoji(view)

      report(ctx.extension, 3, ctx.poll.id)
      assert_poll_open(view)

      report(ctx.extension, 4)
      assert_emoji(view)

      report(ctx.extension, 3, ctx.poll.id)
      assert_poll_open(view)
    end

    test "leaving the slideshow closes it", ctx do
      start_session(ctx.extension)
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 3, ctx.poll.id)
      assert_poll_open(view)

      report(ctx.extension, 0)
      assert_emoji(view)
    end

    test "stopping the Session closes it", ctx do
      session = start_session(ctx.extension)
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 3, ctx.poll.id)
      assert_poll_open(view)

      stop_session(ctx.extension, session)
      assert_emoji(view)
    end

    test "it opens when the Session starts with its slide already showing", ctx do
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 3, ctx.poll.id)
      assert_emoji(view)

      start_session(ctx.extension)
      assert_poll_open(view)
    end

    test "going straight from one Poll to another switches to the second", ctx do
      second = poll_fixture(ctx.talk, %{title: "And now?"})
      start_session(ctx.extension)
      view = join_talk(ctx.conn, ctx.talk)

      report(ctx.extension, 3, ctx.poll.id)
      report(ctx.extension, 4, second.id)
      assert_poll_open(view, "And now?")
    end

    test "only the first matching slide opens it", ctx do
      start_session(ctx.extension)
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 3, ctx.poll.id)

      report(ctx.extension, 4, ctx.poll.id)
      assert_emoji(view)
    end

    test "a Poll from another Talk, or a made-up one, counts as no match", ctx do
      other = poll_fixture(talk_fixture(ctx.user))
      start_session(ctx.extension)
      view = join_talk(ctx.conn, ctx.talk)

      for poll_id <- [other.id, -1, "#{ctx.poll.id}", %{}, 9_999_999_999_999_999_999_999] do
        report(ctx.extension, 3, poll_id)
        assert_emoji(view)
      end
    end

    test "a missing or nonsensical shape doesn't matter", ctx do
      start_session(ctx.extension)
      view = join_talk(ctx.conn, ctx.talk)

      for aspect <- [nil, 0, -1, "wide"] do
        report(ctx.extension, 3, ctx.poll.id, aspect)
        assert_poll_open(view)
        report(ctx.extension, 4)
      end
    end
  end

  # Every slide report reads the database, which must not cost the extension its
  # connection: Reactions depend on it too.
  @tag :capture_log
  test "a busy database doesn't drop the extension, and the emoji come back", ctx do
    start_session(ctx.extension)
    view = join_talk(ctx.conn, ctx.talk)
    report(ctx.extension, 3, ctx.poll.id)
    assert_poll_open(view)

    Process.unlink(ctx.extension.channel_pid)
    release = hold_connection()
    ref = ChannelTest.push(ctx.extension, "slide_changed", %{"slide" => 4})
    ChannelTest.assert_reply(ref, :ok, _, 5_000)
    release.()

    assert_emoji(view)
    report(ctx.extension, 3, ctx.poll.id)
    assert_poll_open(view)
  end

  describe "the Participant page" do
    setup ctx do
      {:ok, session: start_session(ctx.extension)}
    end

    test "shows a Participant who joins or refreshes the open Poll", ctx do
      report(ctx.extension, 3, ctx.poll.id)
      ctx.conn |> join_talk(ctx.talk) |> assert_poll_open()
    end

    # The Pro plan has no Participant limit, so its Participants are connected
    # without claiming a Place.
    test "shows it on an unlimited Plan too", ctx do
      ctx.user |> Ecto.Changeset.change(plan: :pro) |> Repo.update!()
      report(ctx.extension, 3, ctx.poll.id)
      {:ok, view, _html} = live(ctx.conn, "/t/#{ctx.talk.slug}")
      assert_poll_open(view)
    end

    test "has one row per typed answer, and no emoji stream", ctx do
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 3, ctx.poll.id)

      assert has_element?(view, "#poll-talk-title", "Databases")
      assert has_element?(view, "#poll-options button:nth-child(1)", ~r/A\s+Postgres/)
      assert has_element?(view, "#poll-options button:nth-child(2)", ~r/B\s+SQLite/)
      refute has_element?(view, "#poll-options button:nth-child(3)")
      refute has_element?(view, "#emoji-stream")
    end

    test "has one tile per letter and an instruction when no answers are typed", ctx do
      letters = poll_fixture(ctx.talk, %{title: "Letters", options: List.duplicate(%{}, 3)})
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 5, letters.id)

      for {letter, n} <- [{"A", 1}, {"B", 2}, {"C", 3}],
          do: assert(has_element?(view, "#poll-options button:nth-child(#{n})", letter))

      refute has_element?(view, "#poll-options button:nth-child(4)")
      assert has_element?(view, "#poll-hint", "Tap the letter of your answer on the slide")
      assert has_element?(view, "#emoji-stream")
    end
  end

  describe "the Session's copy" do
    defp copies(session) do
      import Ecto.Query

      Repo.all(from p in SessionPoll, where: p.talk_session_id == ^session.id, preload: :options)
    end

    test "is made once, with the title, options, order, time and slide number", ctx do
      session = start_session(ctx.extension)
      assert copies(session) == []

      report(ctx.extension, 3, ctx.poll.id)
      report(ctx.extension, 4)
      report(ctx.extension, 3, ctx.poll.id)

      assert [copy] = copies(session)
      assert copy.poll_id == ctx.poll.id
      assert copy.title == "Which one?"
      assert copy.slide_number == 3
      assert DateTime.diff(DateTime.utc_now(), copy.opened_at) in 0..5
      [a, b] = ctx.poll.options

      assert [
               %{position: 0, text: "Postgres", poll_option_id: a_id},
               %{position: 1, text: "SQLite", poll_option_id: b_id}
             ] = copy.options

      assert {a_id, b_id} == {a.id, b.id}
    end

    test "belongs to one Session, so the next one makes its own", ctx do
      first = start_session(ctx.extension)
      report(ctx.extension, 3, ctx.poll.id)
      stop_session(ctx.extension, first)

      second = start_session(ctx.extension)
      report(ctx.extension, 7, ctx.poll.id)

      assert [%{slide_number: 3}] = copies(first)
      assert [%{slide_number: 7}] = copies(second)
    end

    test "isn't made without an Active session", ctx do
      report(ctx.extension, 3, ctx.poll.id)
      assert Repo.aggregate(SessionPoll, :count) == 0
    end

    test "outlasts the Poll, and is deleted with its Session", ctx do
      session = start_session(ctx.extension)
      report(ctx.extension, 3, ctx.poll.id)

      :ok =
        Speechwave.Polls.delete_poll(Scope.for_user(ctx.user), ctx.poll.id)

      assert [%{title: "Which one?", options: [_, _]}] = copies(session)

      {:ok, _} = Talks.delete_session(session)
      assert Repo.aggregate(SessionPoll, :count) == 0
      assert Repo.aggregate(Speechwave.Polls.SessionPollOption, :count) == 0
    end
  end
end
