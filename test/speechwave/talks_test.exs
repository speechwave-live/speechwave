defmodule Speechwave.TalksTest do
  use Speechwave.DataCase

  alias Speechwave.Accounts.Scope
  alias Speechwave.Polls.{Poll, PollOption, SessionPoll, SessionPollOption}
  alias Speechwave.Talks
  alias Speechwave.Talks.Talk

  import Ecto.Query
  import Speechwave.AccountsFixtures
  import Speechwave.TalksFixtures

  defp scope(user), do: %Scope{user: user}

  describe "Talk.changeset/2" do
    test "valid with title and slug" do
      cs = Talk.changeset(%Talk{}, %{title: "Elixir for Rubyists", slug: "elixir-for-rubyists"})
      assert cs.valid?
    end

    test "requires title" do
      cs = Talk.changeset(%Talk{}, %{slug: "test"})
      assert "can't be blank" in errors_on(cs).title
    end

    test "requires slug" do
      cs = Talk.changeset(%Talk{}, %{title: "Test"})
      assert "can't be blank" in errors_on(cs).slug
    end

    test "rejects slug with uppercase letters" do
      cs = Talk.changeset(%Talk{}, %{title: "Test", slug: "My-Slug"})
      assert "only lowercase letters, numbers, and hyphens" in errors_on(cs).slug
    end

    test "rejects slug with spaces" do
      cs = Talk.changeset(%Talk{}, %{title: "Test", slug: "test slug"})
      assert "only lowercase letters, numbers, and hyphens" in errors_on(cs).slug
    end

    test "rejects slug longer than 100 chars" do
      cs = Talk.changeset(%Talk{}, %{title: "Test", slug: String.duplicate("a", 101)})
      assert "should be at most 100 character(s)" in errors_on(cs).slug
    end
  end

  describe "create_talk/2" do
    test "creates a talk owned by the user" do
      user = user_fixture()

      assert {:ok, talk} =
               Talks.create_talk(scope(user), %{
                 title: "Elixir for Rubyists",
                 slug: "elixir-for-rubyists"
               })

      assert talk.title == "Elixir for Rubyists"
      assert talk.slug == "elixir-for-rubyists"
      assert talk.user_id == user.id
    end

    test "returns error on duplicate slug" do
      user = user_fixture()
      {:ok, _} = Talks.create_talk(scope(user), %{title: "Talk 1", slug: "my-talk"})
      assert {:error, cs} = Talks.create_talk(scope(user), %{title: "Talk 2", slug: "my-talk"})
      assert "has already been taken" in errors_on(cs).slug
    end
  end

  describe "list_talks/1" do
    test "returns only talks owned by the scoped user" do
      user_a = user_fixture()
      user_b = user_fixture()
      {:ok, _} = Talks.create_talk(scope(user_a), %{title: "Talk A", slug: "talk-a"})
      {:ok, _} = Talks.create_talk(scope(user_b), %{title: "Talk B", slug: "talk-b"})

      assert [talk] = Talks.list_talks(scope(user_a))
      assert talk.title == "Talk A"
    end
  end

  describe "get_talk!/2" do
    test "returns the talk when owned by the scoped user" do
      user = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user), %{title: "Test", slug: "test-talk"})
      assert Talks.get_talk!(scope(user), talk.id).id == talk.id
    end

    test "raises when talk belongs to a different user" do
      user_a = user_fixture()
      user_b = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user_a), %{title: "Test", slug: "test-talk"})

      assert_raise Ecto.NoResultsError, fn ->
        Talks.get_talk!(scope(user_b), talk.id)
      end
    end
  end

  describe "delete_talk/1" do
    test "deletes the Talk's Polls and its Sessions' copies, with their options and Votes, and no others" do
      user = user_fixture()
      talk = talk_fixture(user)
      other_talk = talk_fixture(user)
      poll = poll_fixture(talk)
      kept = poll_fixture(other_talk)
      talk |> session_fixture() |> session_poll_fixture(poll) |> vote_fixture()
      kept_copy = other_talk |> session_fixture() |> session_poll_fixture(kept)
      kept_vote = vote_fixture(kept_copy)

      assert {:ok, _} = Talks.delete_talk(talk)

      assert Repo.all(from p in Poll, select: p.id) == [kept.id]
      assert Repo.all(from o in PollOption, distinct: true, select: o.poll_id) == [kept.id]
      assert Repo.all(from c in SessionPoll, select: c.id) == [kept_copy.id]

      assert Repo.all(from o in SessionPollOption, distinct: true, select: o.session_poll_id) ==
               [kept_copy.id]

      assert Repo.all(from v in Speechwave.Polls.Vote, select: v.id) == [kept_vote.id]
    end
  end

  describe "get_talk_by_slug/1" do
    test "returns talk when found (no scope — public)" do
      user = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user), %{title: "Test", slug: "test-talk"})
      assert Talks.get_talk_by_slug("test-talk").id == talk.id
    end

    test "returns nil when not found" do
      assert Talks.get_talk_by_slug("nonexistent") == nil
    end
  end

  describe "get_talk_with_owner/1" do
    test "returns talk with user preloaded" do
      user = user_fixture()
      {:ok, _} = Talks.create_talk(scope(user), %{title: "Test", slug: "owner-test"})
      talk = Talks.get_talk_with_owner("owner-test")
      assert talk.user.id == user.id
    end

    test "returns nil when not found" do
      assert Talks.get_talk_with_owner("nonexistent") == nil
    end
  end

  describe "generate_slug/1" do
    test "lowercases and hyphenates words" do
      assert Talks.generate_slug("Elixir for Rubyists") == "elixir-for-rubyists"
    end

    test "removes special characters" do
      assert Talks.generate_slug("Hello, World!") == "hello-world"
    end

    test "collapses multiple spaces" do
      assert Talks.generate_slug("a  b") == "a-b"
    end

    test "trims leading/trailing spaces" do
      assert Talks.generate_slug("  island  ") == "island"
    end
  end

  describe "count_full_sessions_this_month/1" do
    test "counts only sessions longer than 10 minutes this month" do
      user = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user), %{title: "Test", slug: "full-count"})

      now = DateTime.utc_now() |> DateTime.truncate(:second)
      short_end = DateTime.add(now, 5 * 60, :second)
      full_end = DateTime.add(now, 15 * 60, :second)

      # Short session (5 min) — should not count
      Speechwave.Repo.insert!(%Speechwave.Talks.Session{
        talk_id: talk.id,
        label: "Short",
        started_at: now,
        ended_at: short_end
      })

      # Full session (15 min) — should count
      Speechwave.Repo.insert!(%Speechwave.Talks.Session{
        talk_id: talk.id,
        label: "Full",
        started_at: now,
        ended_at: full_end
      })

      # Active session (no ended_at) — should not count
      Speechwave.Repo.insert!(%Speechwave.Talks.Session{
        talk_id: talk.id,
        label: "Active",
        started_at: now,
        ended_at: nil
      })

      assert Talks.count_full_sessions_this_month(scope(user)) == 1
    end

    test "does not count sessions from another user's talks" do
      user_a = user_fixture()
      user_b = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user_a), %{title: "Talk A", slug: "count-isolation"})

      now = DateTime.utc_now() |> DateTime.truncate(:second)
      full_end = DateTime.add(now, 15 * 60, :second)

      Speechwave.Repo.insert!(%Speechwave.Talks.Session{
        talk_id: talk.id,
        label: "Full",
        started_at: now,
        ended_at: full_end
      })

      assert Talks.count_full_sessions_this_month(scope(user_b)) == 0
    end
  end

  describe "start_session/1" do
    test "creates a new session when none is active" do
      user = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user), %{title: "Test", slug: "start-fresh"})

      assert {:ok, session} = Talks.start_session(talk)
      assert session.label == "Session 1"
      assert session.ended_at == nil
    end

    test "closes an existing active session, even a recent one, and starts a new one" do
      user = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user), %{title: "Test", slug: "start-replace"})

      {:ok, first} = Talks.start_session(talk)
      {:ok, second} = Talks.start_session(talk)

      refute first.id == second.id
      assert Talks.get_session(first.id).ended_at != nil
      assert second.label == "Session 2"
      assert second.ended_at == nil
    end
  end

  describe "record_participant_limit_hit/1" do
    test "sets the timestamp the first time and returns :ok" do
      user = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user), %{title: "Test", slug: "limit-hit-first"})
      {:ok, session} = Talks.start_session(talk)

      assert Talks.get_session(session.id).participant_limit_hit_at == nil
      assert :ok = Talks.record_participant_limit_hit(session)
      assert %DateTime{} = Talks.get_session(session.id).participant_limit_hit_at
    end

    test "never overwrites an existing timestamp and returns :ok" do
      user = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user), %{title: "Test", slug: "limit-hit-twice"})
      {:ok, session} = Talks.start_session(talk)

      known = ~U[2026-01-02 03:04:05Z]

      Speechwave.Repo.update_all(
        from(s in Speechwave.Talks.Session, where: s.id == ^session.id),
        set: [participant_limit_hit_at: known]
      )

      assert :ok = Talks.record_participant_limit_hit(session)
      assert Talks.get_session(session.id).participant_limit_hit_at == known
    end
  end

  describe "close_stale_sessions/0" do
    test "closes a session older than the configured timeout" do
      user = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user), %{title: "Test", slug: "stale-old"})

      timeout_hours = Application.get_env(:speechwave, :session_timeout_hours, 4)

      old_start =
        DateTime.utc_now()
        |> DateTime.add(-(timeout_hours + 1) * 3600, :second)
        |> DateTime.truncate(:second)

      session = session_fixture(talk, %{started_at: old_start})

      Talks.close_stale_sessions()

      closed = Talks.get_session(session.id)
      assert closed.ended_at != nil
      assert DateTime.diff(closed.ended_at, old_start, :second) == timeout_hours * 3600
    end

    test "leaves a session within the timeout untouched" do
      user = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user), %{title: "Test", slug: "stale-fresh"})

      session =
        session_fixture(talk, %{started_at: DateTime.utc_now() |> DateTime.truncate(:second)})

      Talks.close_stale_sessions()

      assert Talks.get_session(session.id).ended_at == nil
    end

    test "leaves an already-ended session untouched" do
      user = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user), %{title: "Test", slug: "stale-ended"})

      now = DateTime.utc_now() |> DateTime.truncate(:second)
      old_start = DateTime.add(now, -10 * 3600, :second)
      session = session_fixture(talk, %{started_at: old_start, ended_at: now})

      Talks.close_stale_sessions()

      assert Talks.get_session(session.id).ended_at == now
    end
  end

  describe "close_stale_sessions/0 and count_full_sessions_this_month/1" do
    test "a swept stale session counts toward the monthly limit" do
      user = user_fixture()
      {:ok, talk} = Talks.create_talk(scope(user), %{title: "Test", slug: "stale-counts"})

      timeout_hours = Application.get_env(:speechwave, :session_timeout_hours, 4)

      old_start =
        DateTime.utc_now()
        |> DateTime.add(-(timeout_hours + 1) * 3600, :second)
        |> DateTime.truncate(:second)

      # Shortly after midnight on the 1st, this session started last month.
      start_date = DateTime.to_date(old_start)

      session_fixture(talk, %{started_at: old_start})

      assert Talks.count_full_sessions_this_month(scope(user), start_date) == 0

      Talks.close_stale_sessions()

      assert Talks.count_full_sessions_this_month(scope(user), start_date) == 1
    end
  end
end
