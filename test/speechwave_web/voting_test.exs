defmodule SpeechwaveWeb.VotingTest do
  @moduledoc """
  Participants voting in an open Poll, from the real page to what the server
  has saved.
  """
  use SpeechwaveWeb.PollCase

  import Ecto.Query

  alias Speechwave.Polls.Vote
  alias Speechwave.Reactions
  alias Speechwave.Reactions.Reaction
  alias Speechwave.Repo
  alias Speechwave.Talks

  setup ctx do
    session = start_session(ctx.extension)
    report(ctx.extension, 3, ctx.poll.id)
    {:ok, session: session}
  end

  defp vote(view, letter), do: view |> element("#poll-options button", letter) |> render_click()

  # A tap that was already on its way, or a made-up one: it doesn't depend on the
  # button still being on the page.
  defp send_vote(view, option_id),
    do: render_click(view, "vote", %{"option-id" => to_string(option_id)})

  defp assert_chosen(view, letter) do
    assert has_element?(view, "#poll-options button[aria-pressed=true]", letter)
    refute has_element?(view, "#poll-options button[aria-pressed=true] ~ [aria-pressed=true]")

    assert has_element?(
             view,
             "#poll-hint",
             "You voted #{letter}. You can change it while the poll is open."
           )
  end

  defp assert_none_chosen(view) do
    assert has_element?(view, "#poll-options button[aria-pressed=false]")
    refute has_element?(view, "#poll-options button[aria-pressed=true]")
  end

  defp failed?(view),
    do: has_element?(view, "#vote-failed:not([hidden])", "Tap your answer again")

  # The letters voted for, one per saved Vote.
  defp saved_votes do
    Repo.all(
      from v in Vote,
        join: o in assoc(v, :session_poll_option),
        order_by: v.id,
        select: o.position
    )
    |> Enum.map(&Speechwave.Polls.letter/1)
  end

  test "a tapped option is saved and marked, and can be changed", ctx do
    view = join_talk(ctx.conn, ctx.talk)
    assert_none_chosen(view)

    vote(view, "B")
    assert_chosen(view, "B")
    assert saved_votes() == ["B"]

    vote(view, "A")
    assert_chosen(view, "A")
    assert saved_votes() == ["A"]
  end

  describe "a saved Vote is shown" do
    setup do
      {:ok, browser: Ecto.UUID.generate()}
    end

    test "after a refresh or reconnect", ctx do
      ctx.conn |> join_talk(ctx.talk, ctx.browser) |> vote("B")
      ctx.conn |> join_talk(ctx.talk, ctx.browser) |> assert_chosen("B")
      ctx.conn |> join_talk(ctx.talk) |> assert_none_chosen()
    end

    # These Participants see the Poll before the browser has said who it is.
    test "after a refresh on an unlimited Plan", ctx do
      ctx.user |> Ecto.Changeset.change(plan: :pro) |> Repo.update!()
      ctx.conn |> join_talk(ctx.talk, ctx.browser) |> vote("B")
      ctx.conn |> join_talk(ctx.talk, ctx.browser) |> assert_chosen("B")
    end

    test "when the Poll reopens, including one cast in another tab", ctx do
      view = join_talk(ctx.conn, ctx.talk, ctx.browser)
      other_tab = join_talk(ctx.conn, ctx.talk, ctx.browser)
      vote(view, "B")

      report(ctx.extension, 4)
      assert_emoji(view)

      report(ctx.extension, 3, ctx.poll.id)
      assert_chosen(view, "B")
      assert_chosen(other_tab, "B")
    end

    test "but not in the next Session, which starts without Votes", ctx do
      view = join_talk(ctx.conn, ctx.talk, ctx.browser)
      vote(view, "B")
      stop_session(ctx.extension, ctx.session)

      start_session(ctx.extension)
      report(ctx.extension, 3, ctx.poll.id)
      assert_none_chosen(view)

      vote(view, "A")
      assert_chosen(view, "A")
      assert saved_votes() == ["B", "A"]
    end
  end

  describe "a Vote is ignored" do
    setup do
      {:ok,
       option: Repo.one!(from o in Speechwave.Polls.SessionPollOption, where: o.position == 1)}
    end

    test "once the Speaker has moved on", ctx do
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 4)
      send_vote(view, ctx.option.id)
      assert saved_votes() == []
    end

    # The page still shows the Poll, because the news hasn't reached it.
    test "if the Poll has closed but the page doesn't know yet", ctx do
      view = join_talk(ctx.conn, ctx.talk)
      {:ok, _} = Talks.stop_session(ctx.session)
      vote(view, "B")
      assert saved_votes() == []
      assert_none_chosen(view)
      refute failed?(view)
    end

    test "if the option isn't in the open Poll, or is made up", ctx do
      second = poll_fixture(ctx.talk, %{title: "And now?"})
      view = join_talk(ctx.conn, ctx.talk)
      report(ctx.extension, 5, second.id)

      for id <- [ctx.option.id, "B", "", "99999999999999999999999"], do: send_vote(view, id)
      render_click(view, "vote", %{})
      render_click(view, "vote", %{"option-id" => %{}})

      assert saved_votes() == []
      assert_none_chosen(view)
    end

    test "from someone without a Place", ctx do
      limit = Speechwave.Plans.limit(:participant_limit, :free)

      for n <- 1..limit,
          do: :ok = Speechwave.ParticipantPlaces.claim(ctx.talk.id, limit, "p#{n}", self())

      view = join_talk(ctx.conn, ctx.talk)
      assert has_element?(view, "#talk-full")
      send_vote(view, ctx.option.id)

      # Before the browser has said who it is, it has no Place either.
      {:ok, unclaimed, _html} = live(ctx.conn, "/t/#{ctx.talk.slug}")
      send_vote(unclaimed, ctx.option.id)

      assert saved_votes() == []
    end
  end

  test "choosing the same option again does nothing", ctx do
    view = join_talk(ctx.conn, ctx.talk)
    vote(view, "B")
    past = ~U[2020-01-01 00:00:00Z]
    Repo.update_all(Vote, set: [updated_at: past])

    vote(view, "B")
    assert_chosen(view, "B")
    assert [%{updated_at: ^past}] = Repo.all(Vote)
  end

  test "browsers that send no usable id each get their own Vote", ctx do
    for id <- [nil, "not-a-uuid"] do
      view = join_talk(ctx.conn, ctx.talk, id)
      vote(view, "A")
      vote(view, "B")
      assert_chosen(view, "B")
    end

    assert saved_votes() == ["B", "B"]
    assert [_, _] = Vote |> Repo.all() |> Enum.map(& &1.participant_key) |> Enum.uniq()
  end

  test "the database refuses a second Vote, or one without a key", ctx do
    ctx.conn |> join_talk(ctx.talk) |> vote("A")
    [vote] = Repo.all(Vote)

    again = %Vote{
      session_poll_id: vote.session_poll_id,
      session_poll_option_id: vote.session_poll_option_id,
      participant_key: vote.participant_key
    }

    assert_raise Ecto.ConstraintError, fn -> Repo.insert!(again) end
    assert_raise Exqlite.Error, fn -> Repo.insert!(%Vote{again | participant_key: nil}) end
  end

  describe "a Vote that isn't saved" do
    @tag :capture_log
    test "because the database is busy leaves the earlier choice marked", ctx do
      view = join_talk(ctx.conn, ctx.talk)
      vote(view, "A")

      release = hold_connection()
      vote(view, "B")
      release.()

      assert failed?(view)
      assert_chosen(view, "A")
      assert saved_votes() == ["A"]

      vote(view, "B")
      refute failed?(view)
      assert_chosen(view, "B")
    end

    @tag :capture_log
    test "is forgotten when the Poll closes", ctx do
      view = join_talk(ctx.conn, ctx.talk)
      release = hold_connection()
      vote(view, "B")
      release.()

      report(ctx.extension, 4)
      report(ctx.extension, 3, ctx.poll.id)
      assert_none_chosen(view)
      refute failed?(view)
    end

    # The browser says which Vote it never heard back about. In a browser test
    # the connection really drops.
    test "because the connection dropped is mentioned after the reconnect", ctx do
      browser = Ecto.UUID.generate()
      view = join_talk(ctx.conn, ctx.talk, browser)
      vote(view, "A")
      [a, b] = Repo.all(from o in Speechwave.Polls.SessionPollOption, order_by: o.position)

      for {unsaved, failed?} <- [{b.id, true}, {a.id, false}, {-1, false}] do
        {:ok, view, _html} = live(ctx.conn, "/t/#{ctx.talk.slug}")
        params = %{"id" => browser, "unsaved_vote" => to_string(unsaved)}
        render_hook(view, "participant_key", params)

        assert failed?(view) == failed?
        assert_chosen(view, "A")
      end
    end
  end

  describe "a busy database" do
    @describetag :capture_log

    setup ctx do
      browser = Ecto.UUID.generate()
      view = join_talk(ctx.conn, ctx.talk, browser)
      vote(view, "B")
      [a, b] = Repo.all(from o in Speechwave.Polls.SessionPollOption, order_by: o.position)
      {:ok, browser: browser, view: view, a: a, b: b}
    end

    test "while a Poll reopens only delays showing the Vote", ctx do
      copy = Speechwave.Polls.get_open_poll(ctx.talk.id)
      report(ctx.extension, 4)
      assert_emoji(ctx.view)
      # Back on the Poll slide, with the message to the page sent by hand below so
      # that it arrives while the database is busy.
      Speechwave.CurrentSlides.put(ctx.talk.id, 3, self(), ctx.poll.id)

      release = hold_connection()
      message = %Phoenix.Socket.Broadcast{event: "open_poll_changed", payload: %{poll: copy}}
      send(ctx.view.pid, message)
      assert_poll_open(ctx.view)
      release.()

      # What the page's timer does.
      send(ctx.view.pid, :retry_open_poll)
      assert_chosen(ctx.view, "B")
    end

    test "during a reconnect only delays the Poll, the Vote and whether it was saved", ctx do
      for {unsaved, failed?} <- [{ctx.b, false}, {ctx.a, true}] do
        {:ok, view, _html} = live(ctx.conn, "/t/#{ctx.talk.slug}")
        release = hold_connection()
        params = %{"id" => ctx.browser, "unsaved_vote" => to_string(unsaved.id)}
        render_hook(view, "participant_key", params)
        refute failed?(view)
        release.()

        send(view.pid, :retry_open_poll)
        assert_chosen(view, "B")
        assert failed?(view) == failed?
      end
    end
  end

  test "nobody else's page shows that someone voted", ctx do
    watcher = join_talk(ctx.conn, ctx.talk)
    for letter <- ["A", "B"], do: ctx.conn |> join_talk(ctx.talk) |> vote(letter)
    report(ctx.extension, 3, ctx.poll.id)

    assert_none_chosen(watcher)
    assert has_element?(watcher, "#poll-hint", ~r/^\s*Tap your answer\s*$/)
    assert has_element?(watcher, "#poll-options button:nth-child(1)", ~r/^\s*A\s+Postgres\s*$/)
    assert has_element?(watcher, "#poll-options button:nth-child(2)", ~r/^\s*B\s+SQLite\s*$/)
  end

  test "a Reaction already on its way when the Poll opens counts, and a Vote isn't one", ctx do
    view = join_talk(ctx.conn, ctx.talk)
    vote(view, "B")
    assert Reactions.count_reactions(ctx.session.id) == 0

    render_click(view, "react", %{"emoji" => "🔥"})
    assert Reactions.count_reactions(ctx.session.id) == 1
  end

  test "one person's Votes and Reactions have the same anonymous key", ctx do
    browser = Ecto.UUID.generate()
    view = join_talk(ctx.conn, ctx.talk, browser)
    vote(view, "B")
    render_click(view, "react", %{"emoji" => "🔥"})

    assert [%{participant_key: key}] = Repo.all(Vote)
    assert [%{participant_key: ^key}] = Repo.all(Reaction)
    refute key =~ browser
  end
end
