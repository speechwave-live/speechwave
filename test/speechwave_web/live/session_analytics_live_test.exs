defmodule SpeechwaveWeb.SessionAnalyticsLiveTest do
  use SpeechwaveWeb.ConnCase

  import Ecto.Query, only: [from: 2]
  import Phoenix.LiveViewTest
  import Speechwave.AccountsFixtures
  import Speechwave.TalksFixtures

  setup %{conn: conn} do
    user = user_fixture()
    {:ok, conn: sign_in_user(conn, user), user: user}
  end

  setup %{user: user} do
    talk = talk_fixture(user)
    {:ok, session} = Speechwave.Talks.start_session(talk)
    {:ok, talk: talk, session: session}
  end

  test "renders session label and talk title", %{conn: conn, talk: talk, session: session} do
    {:ok, _view, html} = live(conn, "/sessions/#{session.id}")
    assert html =~ session.label
    assert html =~ talk.title
  end

  test "shows total reaction count", %{conn: conn, session: session} do
    Speechwave.Reactions.create_reaction(session, "❤️", 1)
    Speechwave.Reactions.create_reaction(session, "😂", 1)
    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
    assert has_element?(view, "#total-reactions", "2")
  end

  test "shows distinct reacting participants", %{conn: conn, session: session} do
    Speechwave.Reactions.create_reaction(session, "❤️", 1, "a")
    Speechwave.Reactions.create_reaction(session, "😂", 1, "a")
    Speechwave.Reactions.create_reaction(session, "😂", 1, "b")
    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
    assert has_element?(view, "#reacting-participants", "2")
  end

  test "shows reacting participants on each slide card", %{conn: conn, session: session} do
    Speechwave.Reactions.create_reaction(session, "❤️", 1, "a")
    Speechwave.Reactions.create_reaction(session, "😂", 1, "b")
    Speechwave.Reactions.create_reaction(session, "❤️", 2, "a")
    Speechwave.Reactions.create_reaction(session, "❤️", 3)
    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
    assert has_element?(view, "#slide-reacting-participants-1", "2 participants")
    assert has_element?(view, "#slide-reacting-participants-2", "1 participant")
    refute has_element?(view, "#slide-reacting-participants-3")
  end

  test "hides reacting participants when reactions have no participant key", %{
    conn: conn,
    session: session
  } do
    Speechwave.Reactions.create_reaction(session, "❤️", 1)
    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
    refute has_element?(view, "#reacting-participants")
  end

  test "labels the most-sent emoji as Top emoji", %{conn: conn, session: session} do
    Speechwave.Reactions.create_reaction(session, "😂", 1)
    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
    assert has_element?(view, "#top-emoji-label", "Top emoji")
  end

  test "shows the top slide and top emoji", %{conn: conn, session: session} do
    for {emoji, slide} <- [{"❤️", 2}, {"😂", 2}, {"😂", 2}, {"❤️", 3}, {"😂", 0}, {"😂", 0}, {"😂", 0}] do
      Speechwave.Reactions.create_reaction(session, emoji, slide)
    end

    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
    assert has_element?(view, "#top-slide", "2")
    assert has_element?(view, "#top-emoji", "😂")
  end

  test "ties go to the lowest slide and the first emoji", %{conn: conn, session: session} do
    Speechwave.Reactions.create_reaction(session, "😂", 5)
    Speechwave.Reactions.create_reaction(session, "❤️", 2)
    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
    assert has_element?(view, "#top-slide", "2")
    assert has_element?(view, "#top-emoji", "❤️")
  end

  test "reacting participants ignores reactions without a participant key", %{
    conn: conn,
    session: session
  } do
    Speechwave.Reactions.create_reaction(session, "❤️", 1)
    Speechwave.Reactions.create_reaction(session, "❤️", 1, "a")
    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
    assert has_element?(view, "#reacting-participants", "1")
  end

  test "hides top slide and top emoji without reactions", %{conn: conn, session: session} do
    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
    refute has_element?(view, "#top-slide")
    refute has_element?(view, "#top-emoji")
  end

  test "hides top slide when only general reactions exist", %{conn: conn, session: session} do
    Speechwave.Reactions.create_reaction(session, "❤️", 0)
    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
    refute has_element?(view, "#top-slide")
    assert has_element?(view, "#top-emoji", "❤️")
  end

  test "renders a row for each slide that has reactions", %{conn: conn, session: session} do
    Speechwave.Reactions.create_reaction(session, "❤️", 1)
    Speechwave.Reactions.create_reaction(session, "❤️", 3)
    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
    assert has_element?(view, "#slide-row-1")
    assert has_element?(view, "#slide-row-3")
    refute has_element?(view, "#slide-row-2")
  end

  test "labels General reactions as General", %{conn: conn, session: session} do
    Speechwave.Reactions.create_reaction(session, "❤️", 0)
    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
    assert has_element?(view, "#slide-row-0", "General")
  end

  test "shows compare link when talk has multiple sessions", %{
    conn: conn,
    talk: talk,
    session: session
  } do
    {:ok, s1} = Speechwave.Talks.stop_session(session)
    {:ok, _s2} = Speechwave.Talks.start_session(talk)

    {:ok, view, _html} = live(conn, "/sessions/#{s1.id}")
    assert has_element?(view, "#compare-link")
    refute has_element?(view, "#stats #compare-link")
  end

  test "redirects to dashboard when session id is unknown", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/dashboard"}}} = live(conn, "/sessions/999999")
  end

  test "redirects to dashboard for non-integer session id", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/dashboard"}}} = live(conn, "/sessions/notanumber")
  end

  describe "Session comparison order" do
    # Asserts that `first` leads the heading and the slide columns, and that
    # the colors follow the position: blue for the first, purple for the second.
    defp assert_compared_in_order(view, first, second) do
      assert has_element?(view, "#compare-heading span:nth-of-type(1).text-blue-600", first)
      assert has_element?(view, "#compare-heading span:nth-of-type(2).text-purple-600", second)
      assert has_element?(view, "#compare-column-1 h3.text-blue-600", first)
      assert has_element?(view, "#compare-column-2 h3.text-purple-600", second)
    end

    test "lists the earlier Session first from either Session", %{conn: conn, talk: talk} do
      # Inserted in reverse, so the order has to come from the start time.
      later = session_fixture(talk, %{label: "Evening", started_at: ~U[2026-05-02 18:00:00Z]})
      earlier = session_fixture(talk, %{label: "Morning", started_at: ~U[2026-05-02 09:00:00Z]})
      reaction_fixture(earlier, "🔥", 1)
      reaction_fixture(later, "🎉", 1)

      for {viewed, other} <- [{earlier, later}, {later, earlier}] do
        {:ok, view, _html} = live(conn, "/sessions/#{viewed.id}/compare/#{other.id}")

        assert_compared_in_order(view, "Morning", "Evening")
        assert has_element?(view, "#compare-column-1", "🔥")
        assert has_element?(view, "#compare-column-2", "🎉")
        # The rest of the page is still about the Session being viewed.
        assert has_element?(view, "h1", viewed.label)
      end
    end

    test "keeps a stable order when both Sessions started in the same second",
         %{conn: conn, talk: talk} do
      started_at = ~U[2026-05-02 09:00:00Z]
      one = session_fixture(talk, %{label: "Created first", started_at: started_at})
      two = session_fixture(talk, %{label: "Created second", started_at: started_at})

      for {viewed, other} <- [{one, two}, {two, one}] do
        {:ok, view, _html} = live(conn, "/sessions/#{viewed.id}/compare/#{other.id}")
        assert_compared_in_order(view, "Created first", "Created second")
      end
    end

    test "labels each column with its own Session when their Reactions are the same",
         %{conn: conn, talk: talk} do
      earlier = session_fixture(talk, %{label: "Morning", started_at: ~U[2026-05-02 09:00:00Z]})
      later = session_fixture(talk, %{label: "Evening", started_at: ~U[2026-05-02 18:00:00Z]})
      for session <- [earlier, later], do: reaction_fixture(session, "🔥", 1)

      {:ok, view, _html} = live(conn, "/sessions/#{earlier.id}/compare/#{later.id}")

      assert_compared_in_order(view, "Morning", "Evening")
    end
  end

  test "ignores a compare session that belongs to another user",
       %{conn: conn, session: session} do
    other_talk = talk_fixture(user_fixture())
    {:ok, other_session} = Speechwave.Talks.start_session(other_talk)
    Speechwave.Reactions.create_reaction(other_session, "🔥", 1)

    {:ok, view, _html} = live(conn, "/sessions/#{session.id}/compare/#{other_session.id}")

    refute has_element?(view, "#compare-section")
  end

  test "ignores a compare session from a different talk of the same user",
       %{conn: conn, user: user, session: session} do
    other_talk = talk_fixture(user)
    {:ok, other_session} = Speechwave.Talks.start_session(other_talk)

    {:ok, view, _html} = live(conn, "/sessions/#{session.id}/compare/#{other_session.id}")

    refute has_element?(view, "#compare-section")
  end

  test "shows the authenticated header nav, not the public nav", %{conn: conn, session: session} do
    {:ok, view, _html} = live(conn, "/sessions/#{session.id}")

    assert has_element?(view, "header a[href='/users/settings']")
    refute render(view) =~ "Get started free"
  end

  describe "reaction timeline" do
    # Five reactions over 70 seconds: the axis is 70 s long, so buckets are
    # 10 s wide and there are 8 of them (0..7). Bucket 2 (0:20) is the peak.
    defp seed_timeline(session) do
      timed_reaction_fixture(session, 0, "❤️", 1)
      timed_reaction_fixture(session, 22, "😂", 2, "aud-a")
      timed_reaction_fixture(session, 25, "😂", 2, "aud-b")
      timed_reaction_fixture(session, 28, "❤️", 2, "aud-a")
      timed_reaction_fixture(session, 70, "🔥", 3)
    end

    # Reads the JSON in the chart container's data-timeline attribute.
    defp timeline_data(view) do
      [json] =
        view
        |> element("#reaction-timeline")
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.attribute("data-timeline")

      Jason.decode!(json)
    end

    defp aria_label(view) do
      [label] =
        view
        |> element("#reaction-timeline")
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.attribute("aria-label")

      label
    end

    test "renders the timeline container with its data", %{conn: conn, session: session} do
      seed_timeline(session)
      {:ok, view, _html} = live(conn, "/sessions/#{session.id}")

      assert has_element?(view, "#reaction-timeline[phx-update='ignore'][role='img']")

      assert timeline_data(view) == %{
               "bucket_seconds" => 10,
               "counts" => [1, 0, 3, 0, 0, 0, 0, 1],
               "peak" => %{"index" => 2, "count" => 3},
               "slide_starts" => [
                 %{"slide" => 1, "offset_seconds" => 0},
                 %{"slide" => 2, "offset_seconds" => 22},
                 %{"slide" => 3, "offset_seconds" => 70}
               ]
             }
    end

    test "aria-label mentions the total and the peak", %{conn: conn, session: session} do
      seed_timeline(session)
      {:ok, view, _html} = live(conn, "/sessions/#{session.id}")

      assert aria_label(view) == "Reaction timeline: 5 reactions, busiest at 0:20"
    end

    test "has no timeline for an empty session", %{conn: conn, session: session} do
      {:ok, view, _html} = live(conn, "/sessions/#{session.id}")

      refute has_element?(view, "#reaction-timeline")
      assert has_element?(view, "#no-reactions", "No reactions recorded in this session.")
    end

    test "data attribute never includes participant key", %{conn: conn, session: session} do
      seed_timeline(session)
      {:ok, view, _html} = live(conn, "/sessions/#{session.id}")

      json = view |> timeline_data() |> Jason.encode!()
      refute json =~ "aud-a"
      refute json =~ "aud-b"
      refute json =~ "participant_key"
    end

    test "only general reactions give a timeline with no slide starts", %{
      conn: conn,
      session: session
    } do
      timed_reaction_fixture(session, 0, "❤️", 0)
      timed_reaction_fixture(session, 15, "❤️", 0)
      {:ok, view, _html} = live(conn, "/sessions/#{session.id}")

      assert has_element?(view, "#reaction-timeline")
      assert %{"slide_starts" => [], "counts" => [1, 1]} = timeline_data(view)
    end
  end

  describe "session times" do
    test "gives the start and end as ISO 8601 UTC for the browser to localise", %{
      conn: conn,
      session: session
    } do
      ended_at = DateTime.add(session.started_at, 45 * 60, :second)

      Speechwave.Repo.update_all(
        from(s in Speechwave.Talks.Session, where: s.id == ^session.id),
        set: [ended_at: ended_at]
      )

      {:ok, view, _html} = live(conn, "/sessions/#{session.id}")

      start_iso = DateTime.to_iso8601(session.started_at)
      end_iso = DateTime.to_iso8601(ended_at)

      assert has_element?(
               view,
               ~s(#session-start[phx-hook][datetime="#{start_iso}"])
             )

      assert has_element?(view, ~s(#session-end[phx-hook][datetime="#{end_iso}"]))
    end

    test "labels the server's fallback text as UTC", %{conn: conn, session: session} do
      {:ok, view, _html} = live(conn, "/sessions/#{session.id}")

      assert view |> element("#session-start") |> render() =~ "UTC"
    end

    test "has no end time while the session is active", %{conn: conn, session: session} do
      {:ok, view, _html} = live(conn, "/sessions/#{session.id}")

      assert has_element?(view, "#session-start")
      refute has_element?(view, "#session-end")
    end
  end

  describe "participant limit" do
    # Sets the limit-hit time to `minutes` after the session started.
    defp hit_limit_after(session, minutes) do
      hit_at = DateTime.add(session.started_at, minutes * 60, :second)

      Speechwave.Repo.update_all(
        from(s in Speechwave.Talks.Session, where: s.id == ^session.id),
        set: [participant_limit_hit_at: hit_at]
      )

      hit_at
    end

    for {minutes, text} <- [
          {0, "less than a minute"},
          {1, "1 minute"},
          {23, "23 minutes"},
          {65, "1 hour 5 minutes"},
          {120, "2 hours"}
        ] do
      test "shows the limit hit #{minutes} minutes in as #{text}", %{conn: conn, session: session} do
        hit_limit_after(session, unquote(minutes))
        {:ok, view, _html} = live(conn, "/sessions/#{session.id}")

        assert has_element?(view, "#limit-hit")

        assert view |> element("#limit-hit") |> render() =~
                 "Participant limit reached #{unquote(text)} after the session began"
      end
    end

    test "gives the hit time as ISO 8601 UTC for the browser to localise", %{
      conn: conn,
      session: session
    } do
      hit_at = hit_limit_after(session, 23)
      {:ok, view, _html} = live(conn, "/sessions/#{session.id}")

      iso = DateTime.to_iso8601(hit_at)
      assert has_element?(view, ~s(#limit-hit-time[datetime="#{iso}"]))
    end

    test "counts a hit time before the start as zero minutes" do
      started = ~U[2026-11-05 20:00:00Z]

      assert SpeechwaveWeb.SessionAnalyticsLive.limit_hit_after(started, ~U[2026-11-05 19:50:00Z]) ==
               "less than a minute"

      assert SpeechwaveWeb.SessionAnalyticsLive.limit_hit_after(started, ~U[2026-11-05 20:01:59Z]) ==
               "1 minute"
    end

    test "is absent when the limit was never hit", %{conn: conn, session: session} do
      {:ok, view, _html} = live(conn, "/sessions/#{session.id}")
      refute has_element?(view, "#limit-hit")
    end
  end
end
