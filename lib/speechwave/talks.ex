defmodule Speechwave.Talks do
  @moduledoc """
  The Talks context — the primary API for managing talks and live sessions.

  A **Talk** is a named event created by a speaker. Each Talk has a unique
  slug used in the audience-facing URL. Most operations accept a `Scope`
  (which wraps the authenticated user) so queries are always filtered to the
  right owner and never accidentally leak another user's data.

  A **Session** represents one live run of a talk — the window during which
  the audience can send reactions. A session is started with `start_session/1`
  and closed with `stop_session/1`. Analytics queries in `Speechwave.Reactions`
  operate on a session's ID.

  Starting or ending a Session, in any way, can open or close a Poll, so each
  function here that does either also calls `Speechwave.Polls.update_open_poll/1`.
  """
  import Ecto.Query

  alias Speechwave.Accounts.Scope
  alias Speechwave.DbBackup
  alias Speechwave.Polls
  alias Speechwave.Repo
  alias Speechwave.Talks.Session
  alias Speechwave.Talks.Talk

  # ---------------------------------------------------------------------------
  # Talks — scope-aware (requires authenticated user)
  # ---------------------------------------------------------------------------

  def list_talks(%Scope{user: user}) do
    Repo.all(from t in Talk, where: t.user_id == ^user.id, order_by: [desc: t.inserted_at])
  end

  def get_talk!(%Scope{user: user}, id) do
    Repo.get_by!(Talk, id: id, user_id: user.id)
  end

  def create_talk(%Scope{user: user}, attrs) do
    %Talk{user_id: user.id}
    |> Talk.changeset(attrs)
    |> Repo.insert()
  end

  def delete_talk(%Talk{} = talk) do
    with {:ok, deleted} <- Repo.delete(talk) do
      Polls.update_open_poll(talk.id)
      {:ok, deleted}
    end
  end

  # ---------------------------------------------------------------------------
  # Talks — public (no auth required, used by channel and audience views)
  # ---------------------------------------------------------------------------

  def get_talk_by_slug(slug), do: Repo.get_by(Talk, slug: slug)

  @doc "Returns talk with user preloaded. Used by ReactionChannel to check plan limits."
  def get_talk_with_owner(slug) do
    Repo.one(from t in Talk, where: t.slug == ^slug, preload: [:user])
  end

  # ---------------------------------------------------------------------------
  # Sessions
  # ---------------------------------------------------------------------------

  @doc """
  Records the moment a session first turned a visitor away because of the
  participant limit. Only the first call writes: the `is_nil` guard in the
  query means later calls match no rows and the original time is kept.
  """
  def record_participant_limit_hit(%Session{id: id}) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    from(s in Session, where: s.id == ^id and is_nil(s.participant_limit_hit_at))
    |> Repo.update_all(set: [participant_limit_hit_at: now])

    :ok
  end

  def start_session(%Talk{} = talk) do
    case get_active_session(talk.id) do
      nil ->
        insert_session(talk)

      existing ->
        {:ok, _} = stop_session(existing)
        insert_session(talk)
    end
  end

  def stop_session(%Session{ended_at: ended_at} = session) when not is_nil(ended_at) do
    {:ok, session}
  end

  def stop_session(%Session{} = session) do
    changeset =
      Session.changeset(session, %{ended_at: DateTime.utc_now() |> DateTime.truncate(:second)})

    with {:ok, stopped} <- Repo.update(changeset) do
      DbBackup.session_ended()
      Polls.update_open_poll(stopped.talk_id)
      {:ok, stopped}
    end
  end

  def get_active_session(talk_id) do
    Repo.one(
      from s in Session,
        where: s.talk_id == ^talk_id and is_nil(s.ended_at),
        limit: 1
    )
  end

  def get_session(id), do: Repo.get(Session, id)
  def get_session!(id), do: Repo.get!(Session, id)

  def list_sessions(talk_id) do
    from(s in Session,
      where: s.talk_id == ^talk_id,
      left_join: r in assoc(s, :reactions),
      group_by: s.id,
      select: %{session: s, reaction_count: count(r.id)},
      order_by: [desc: s.started_at, desc: s.id]
    )
    |> Repo.all()
  end

  def rename_session(%Session{} = session, label) when is_binary(label) do
    session
    |> Session.changeset(%{label: label})
    |> Repo.update()
  end

  def delete_session(%Session{} = session) do
    with {:ok, deleted} <- Repo.delete(session) do
      Polls.update_open_poll(deleted.talk_id)
      {:ok, deleted}
    end
  end

  @doc """
  Closes any session left open past `:session_timeout_hours` (config,
  default 4). `ended_at` is set to the moment the session actually timed
  out (`started_at` plus the timeout), not to the time this sweep ran, so
  recorded duration reflects the timeout window rather than sweep-cycle lag.
  Called periodically by `Speechwave.Talks.SessionReaper`.
  """
  def close_stale_sessions do
    timeout_hours = Application.get_env(:speechwave, :session_timeout_hours, 4)
    cutoff = DateTime.add(DateTime.utc_now(), -timeout_hours * 3600, :second)

    expired = Repo.all(from s in Session, where: is_nil(s.ended_at) and s.started_at < ^cutoff)

    Enum.each(expired, fn session ->
      expired_at = DateTime.add(session.started_at, timeout_hours * 3600, :second)

      session
      |> Session.changeset(%{ended_at: expired_at})
      |> Repo.update()

      Polls.update_open_poll(session.talk_id)
    end)

    if expired != [], do: DbBackup.session_ended()

    :ok
  end

  @doc """
  Counts completed sessions longer than 10 minutes (600 seconds) in the current
  calendar month for the scoped user across all their talks.
  Used to enforce the free plan `full_sessions_per_month` limit.

  A session belongs to the month it started in. `today` decides which month is
  the current one; tests pass it so they don't depend on the date they run.
  """
  def count_full_sessions_this_month(%Scope{user: user}, today \\ Date.utc_today()) do
    beginning_of_month =
      today
      |> Date.beginning_of_month()
      |> DateTime.new!(~T[00:00:00])

    Repo.aggregate(
      from(s in Session,
        join: t in Talk,
        on: t.id == s.talk_id and t.user_id == ^user.id,
        where: s.started_at >= ^beginning_of_month,
        where: not is_nil(s.ended_at),
        where: fragment("(strftime('%s', ?) - strftime('%s', ?)) > 600", s.ended_at, s.started_at)
      ),
      :count
    )
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  def generate_slug(title) do
    title
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9\s]/, "")
    |> String.trim()
    |> String.replace(~r/\s+/, "-")
  end

  defp count_sessions(talk_id) do
    Repo.aggregate(from(s in Session, where: s.talk_id == ^talk_id), :count)
  end

  defp insert_session(talk) do
    n = count_sessions(talk.id)

    changeset =
      Session.changeset(%Session{talk_id: talk.id}, %{
        label: "Session #{n + 1}",
        started_at: DateTime.utc_now() |> DateTime.truncate(:second)
      })

    with {:ok, session} <- Repo.insert(changeset) do
      # The slide already showing may be a Poll slide.
      Polls.update_open_poll(talk.id)
      {:ok, session}
    end
  end
end
