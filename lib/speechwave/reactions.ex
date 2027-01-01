defmodule Speechwave.Reactions do
  @moduledoc """
  The Reactions context — records and aggregates audience emoji reactions.

  Reactions are attached to a `Session` and optionally to a slide number
  (defaults to 0 when slide tracking is not in use). The main write path is
  `create_reaction/3`, called from the audience LiveView on each tap.

  The read functions (`count_reactions/1`, `slide_reaction_totals/1`) power
  the Session analytics in `SessionAnalyticsLive`.
  """
  import Ecto.Query

  require Logger

  alias Plug.Crypto.KeyGenerator
  alias Speechwave.Reactions.Reaction
  alias Speechwave.Reactions.Timeline
  alias Speechwave.Repo
  alias Speechwave.Talks
  alias Speechwave.Talks.Session

  # Seconds between a timestamp column and `start_unix`, computed in SQL.
  # SQLite stores :utc_datetime as text, so strftime('%s', ...) converts it
  # to a Unix epoch (as text) and CAST makes it an integer. A macro, because
  # Ecto query fragments must be known at compile time.
  defmacrop offset_seconds(field, start_unix) do
    quote do
      fragment(
        "CAST(strftime('%s', ?) AS INTEGER) - ?",
        unquote(field),
        unquote(start_unix)
      )
    end
  end

  # `participant_key` is set on the struct rather than cast, since it is
  # assigned by the server and never taken from user input.
  def create_reaction(%Session{} = session, emoji, slide_number \\ 0, participant_key \\ nil) do
    %Reaction{talk_session_id: session.id, participant_key: participant_key}
    |> Reaction.changeset(%{emoji: emoji, slide_number: slide_number})
    |> Repo.insert()
  end

  @doc """
  Records one audience tap against the talk's active session, if it has one.

  Returns `:ok` when the reaction was stored and also when there is nothing to
  store it against (no active session). Returns `{:error, :db_busy}` when the
  database could not take the write in time.

  Under load there are two ways that happens, and Ecto *raises* in both
  instead of returning an error tuple. Left alone, the exception would crash
  the audience member's LiveView, so `busy_error?/1` picks them out and we
  rescue just those:

    * every pooled connection is in use, and waiting for one times out
      (`DBConnection.ConnectionError`);
    * SQLite allows one writer at a time, and another connection held the
      write lock for longer than SQLite's busy timeout (`Exqlite.Error` with
      "Database busy", or "database is locked" when it was a transaction that
      couldn't start or commit). Both were reproduced in the release image.

  Any other exception, a real bug, is re-raised.

  The reaction is lost from the analytics in that case, so the failure is
  logged and counted through telemetry as `[:speechwave, :reaction,
  :insert_failed]`. The event means "could not record": it also fires when
  only the session lookup timed out, because then we cannot know whether
  there was a session to record against, and it can in principle fire for a
  write that committed just before the timeout. Treat it as a count of
  reactions that may be missing from analytics, not an exact tally.

  The log line carries the exception's first line only, so no SQL, emoji or
  participant key or client ID.
  """
  def record_reaction(talk_id, emoji, slide_number, client_id) do
    case Talks.get_active_session(talk_id) do
      nil ->
        :ok

      session ->
        create_reaction(session, emoji, slide_number, participant_key(session, client_id))
        :ok
    end
  rescue
    error in [DBConnection.ConnectionError, Exqlite.Error] ->
      if busy_error?(error) do
        first_line = error |> Exception.message() |> String.split("\n") |> hd()
        Logger.warning("reaction not recorded, database busy: #{first_line}")
        :telemetry.execute([:speechwave, :reaction, :insert_failed], %{count: 1}, %{})
        {:error, :db_busy}
      else
        reraise error, __STACKTRACE__
      end
  end

  @doc false
  # True for the two "database too busy" failures described above, false for
  # everything else.
  def busy_error?(%DBConnection.ConnectionError{}), do: true
  def busy_error?(%Exqlite.Error{message: "Database busy" <> _}), do: true
  def busy_error?(%Exqlite.Error{message: "database is locked" <> _}), do: true
  def busy_error?(_other), do: false

  # What we store is a keyed hash of the session and the browser's UUID, never
  # the UUID itself. Reloads within a session hash to the same value, so the
  # reacting participants count works, but the same browser in another session hashes to an
  # unrelated value, so reactions cannot be linked across sessions. Reactions
  # sent before the browser's UUID arrives have no participant key (nil) and are
  # not counted as reacting participants.
  #
  # Deriving the key is deliberately slow (PBKDF2), and the secret and salt
  # never change, so `cache: Plug.Keys` (an ETS table Plug provides) lets every
  # tap after the first reuse it.
  defp participant_key(_session, nil), do: nil

  defp participant_key(session, client_id) do
    key =
      KeyGenerator.generate(
        SpeechwaveWeb.Endpoint.config(:secret_key_base),
        # The salt keeps its original name: changing it would rehash the keys
        # of live sessions and double count their participants.
        "audience id",
        length: 32,
        cache: Plug.Keys
      )

    :crypto.mac(:hmac, :sha256, key, "#{session.id}:#{client_id}")
    |> Base.encode16(case: :lower)
  end

  def count_reactions(session_id) do
    Repo.aggregate(from(r in Reaction, where: r.talk_session_id == ^session_id), :count)
  end

  @doc """
  Number of reacting participants in the session (distinct participants who reacted), or `nil`
  when no reaction carries a participant key (sessions recorded before participant
  tracking existed).
  """
  def count_reacting_participants(session_id) do
    count =
      Repo.one(
        from(r in Reaction,
          where: r.talk_session_id == ^session_id,
          select: count(r.participant_key, :distinct)
        )
      )

    if count == 0, do: nil, else: count
  end

  @doc """
  Reacting participants on each slide, as `%{slide_number => count}`.
  General reactions are stored as slide 0. Slides where no reaction carries a participant
  ID are absent from the map.
  """
  def slide_reacting_participant_counts(session_id) do
    from(r in Reaction,
      where: r.talk_session_id == ^session_id,
      group_by: r.slide_number,
      having: count(r.participant_key, :distinct) > 0,
      select: {r.slide_number, count(r.participant_key, :distinct)}
    )
    |> Repo.all()
    |> Map.new()
  end

  @doc """
  The reaction timeline for one session, or `nil`
  when the session has no reactions.

  Returns `%{bucket_seconds:, counts:, peak:, slide_starts:}`:

    * `counts` has one reaction count per time bucket, starting at the
      session start. The axis ends at the last reaction, capped at
      `ended_at` when the session has ended. (Sessions closed by the
      stale-session sweep get an `ended_at` hours after the talk really
      finished, so `ended_at` alone would stretch the chart.)
    * Reactions stamped before the start count in bucket 0; reactions past
      the axis end count in the last bucket.
    * `peak` is the busiest bucket, ties going to the earliest.
    * `slide_starts` gives, for each slide above 0, the offset of its first
      reaction, sorted by offset then slide.

  Only integers are returned, so the map encodes with `Jason`, and no
  participant data is included.
  """
  def timeline(%Session{} = session) do
    start = DateTime.to_unix(session.started_at)
    base = from(r in Reaction, where: r.talk_session_id == ^session.id)

    # Query 1: the latest reaction offset; nil means no reactions at all.
    case Repo.one(from(r in base, select: max(offset_seconds(r.inserted_at, ^start)))) do
      nil -> nil
      last_offset -> build_timeline(session, base, start, last_offset)
    end
  end

  defp build_timeline(session, base, start, last_offset) do
    axis_seconds = axis_seconds(session, max(last_offset, 0))
    bucket = Timeline.bucket_seconds(axis_seconds)

    # Query 2: counts per bucket. SQLite's two-argument MAX is a scalar
    # "greater of", which folds early reactions into bucket 0; integer
    # division of two integers truncates, giving the bucket index.
    pairs =
      from(r in base,
        group_by: selected_as(:bucket),
        select:
          {selected_as(
             fragment("MAX(?, 0) / ?", offset_seconds(r.inserted_at, ^start), ^bucket),
             :bucket
           ), count(r.id)}
      )
      |> Repo.all()

    counts = Timeline.dense_counts(pairs, div(axis_seconds, bucket))

    # Query 3: first reaction on each real slide (General reactions, stored as slide 0, have no slide).
    slide_starts =
      from(r in base,
        where: r.slide_number > 0,
        group_by: r.slide_number,
        select: {r.slide_number, min(offset_seconds(r.inserted_at, ^start))}
      )
      |> Repo.all()
      |> Enum.map(fn {slide, offset} -> %{slide: slide, offset_seconds: max(offset, 0)} end)
      |> Enum.sort_by(&{&1.offset_seconds, &1.slide})

    %{
      bucket_seconds: bucket,
      counts: counts,
      peak: Timeline.peak(counts),
      slide_starts: slide_starts
    }
  end

  # The axis runs to the last reaction, but never past the session's end.
  defp axis_seconds(%Session{ended_at: nil}, last_offset), do: last_offset

  defp axis_seconds(%Session{ended_at: ended_at, started_at: started_at}, last_offset) do
    min(last_offset, max(DateTime.diff(ended_at, started_at, :second), 0))
  end

  def slide_reaction_totals(session_id) do
    from(r in Reaction,
      where: r.talk_session_id == ^session_id,
      group_by: [r.slide_number, r.emoji],
      select: %{slide_number: r.slide_number, emoji: r.emoji, count: count(r.id)},
      order_by: [asc: r.slide_number]
    )
    |> Repo.all()
  end
end
