defmodule Speechwave.TalksFixtures do
  @moduledoc false
  # Test factory module. talk_fixture/2 and session_fixture/2 insert records
  # and return the structs, following the convention from phx.gen.auth's
  # AccountsFixtures. Import in test files with:
  #   import Speechwave.TalksFixtures

  import Ecto.Query

  alias Speechwave.Accounts.Scope

  def talk_fixture(user, attrs \\ %{}) do
    n = System.unique_integer([:positive])

    {:ok, talk} =
      Speechwave.Talks.create_talk(
        %Scope{user: user},
        Enum.into(attrs, %{title: "Test Talk #{n}", slug: "test-talk-#{n}"})
      )

    talk
  end

  # A Poll with 4 options and no typed answers unless attrs say otherwise.
  def poll_fixture(talk, attrs \\ %{}) do
    n = System.unique_integer([:positive])
    scope = Scope.for_user(Speechwave.Repo.preload(talk, :user).user)

    {:ok, poll} =
      Speechwave.Polls.create_poll(
        scope,
        talk.id,
        Enum.into(attrs, %{title: "Test Poll #{n}", options: List.duplicate(%{text: nil}, 4)})
      )

    poll
  end

  def session_fixture(talk, attrs \\ %{}) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Speechwave.Repo.insert!(%Speechwave.Talks.Session{
      talk_id: talk.id,
      label: Map.get(attrs, :label, "Session 1"),
      started_at: Map.get(attrs, :started_at, now),
      ended_at: Map.get(attrs, :ended_at, nil)
    })
  end

  # A Session's copy of a Poll, as made when the Poll first opens. Inserted
  # directly, because opening a Poll for real needs a slide report.
  def session_poll_fixture(session, poll, slide_number \\ 1) do
    Speechwave.Repo.insert!(%Speechwave.Polls.SessionPoll{
      talk_session_id: session.id,
      poll_id: poll.id,
      title: poll.title,
      slide_number: slide_number,
      opened_at: DateTime.utc_now(:second),
      options:
        for option <- poll.options do
          %Speechwave.Polls.SessionPollOption{
            poll_option_id: option.id,
            position: option.position,
            text: option.text
          }
        end
    })
  end

  # A Vote for the first option of a Session's copy of a Poll.
  def vote_fixture(session_poll) do
    Speechwave.Repo.insert!(%Speechwave.Polls.Vote{
      session_poll_id: session_poll.id,
      session_poll_option_id: hd(session_poll.options).id,
      participant_key: "key-#{System.unique_integer([:positive])}"
    })
  end

  def reaction_fixture(session, emoji, slide_number \\ 0, participant_key \\ nil) do
    {:ok, reaction} =
      Speechwave.Reactions.create_reaction(session, emoji, slide_number, participant_key)

    reaction
  end

  # Inserts a reaction stamped `offset_seconds` after `session.started_at`
  # (negative offsets land before the start). Inserted directly so the
  # timestamp can be chosen; create_reaction/4 always stamps "now".
  def timed_reaction_fixture(
        session,
        offset_seconds,
        emoji \\ "❤️",
        slide_number \\ 1,
        participant_key \\ nil
      ) do
    at = DateTime.add(session.started_at, offset_seconds, :second)

    Speechwave.Repo.insert!(%Speechwave.Reactions.Reaction{
      talk_session_id: session.id,
      emoji: emoji,
      slide_number: slide_number,
      participant_key: participant_key,
      inserted_at: at,
      updated_at: at
    })
  end

  # A talk with one active (unstopped) session and no reactions. Replaces
  # scripts/manual_tests/seed_active_session.exs for browser tests.
  def talk_with_active_session_fixture(user) do
    talk = talk_fixture(user)
    {:ok, session} = Speechwave.Talks.start_session(talk)
    %{talk: talk, session: session}
  end

  # A talk with two finished sessions and a few reactions on slides 1 and 2.
  # Replaces scripts/manual_tests/seed_sessions.exs for browser tests.
  # Session 1 has 3 reactions (slide 1: fire and heart, slide 2: party popper),
  # session 2 has 2 (slide 1: fire, slide 2: clapping hands).
  def talk_with_two_finished_sessions_fixture(user) do
    talk = talk_fixture(user)

    {:ok, session1} = Speechwave.Talks.start_session(talk)
    reaction_fixture(session1, "🔥", 1)
    reaction_fixture(session1, "❤️", 1)
    reaction_fixture(session1, "🎉", 2)
    {:ok, session1} = Speechwave.Talks.stop_session(session1)

    {:ok, session2} = Speechwave.Talks.start_session(talk)
    reaction_fixture(session2, "🔥", 1)
    reaction_fixture(session2, "👏", 2)
    {:ok, session2} = Speechwave.Talks.stop_session(session2)

    %{talk: talk, session1: session1, session2: session2}
  end

  def backdate_talk(talk, inserted_at) do
    Speechwave.Repo.update_all(
      from(t in Speechwave.Talks.Talk, where: t.id == ^talk.id),
      set: [inserted_at: inserted_at]
    )

    %{talk | inserted_at: inserted_at}
  end

  def backdate_session(session, inserted_at) do
    Speechwave.Repo.update_all(
      from(s in Speechwave.Talks.Session, where: s.id == ^session.id),
      set: [inserted_at: inserted_at]
    )

    %{session | inserted_at: inserted_at}
  end
end
