defmodule Speechwave.Admin.Stats do
  @moduledoc """
  Aggregate queries for the Admin stats page
  (docs/specs/2026-07-06-super-admin-stats-design.md).

  Each metric is `%{current: integer, history: [{Date.t(), integer}]}`.
  `history` covers the last `@history_days` days, oldest first; each day's
  count reflects state as of 23:59:59 UTC that day, and `current` is always
  the same value as the last entry of `history` (state as of "now", which
  falls within today's bucket since no future rows can exist in the DB).

  The `:suspicious` metric also carries `deletions`, the result of
  `suspicious_deletions/1` (`{:ok, [{Date.t(), count}]}` over the same days, or
  `{:error, :unreadable}`): how many suspicious users the
  reaper deleted each day, read from the deletion log. The line chart for
  suspicious users is built from the current `users` table, so it shrinks
  retroactively as the reaper deletes people; `deletions` is the explanation
  for that dip. No other metric has the key.

  History is reconstructed by walking backward from a current aggregate
  total using only rows that changed within the history window, so the
  *result set* pulled into Elixir is bounded by recent activity, not by
  table size. The underlying SQL query is not similarly bounded: no index
  exists yet on the `inserted_at`/`source`/`context` columns these queries
  filter on, so each metric's query is a full scan of its base table.
  Cheap at today's table sizes — see docs/adr/0002-stats-dashboard-reconstructed-history.md before this matters
  at scale.

  Most state transitions tracked here (signup, talk/session creation,
  consent grant/revoke) are monotonic or single-event within the window,
  which is what makes the subtraction-from-current-total reconstruction
  valid. Accepted reporting limitations are recorded in docs/adr/0002-stats-dashboard-reconstructed-history.md.
  """

  import Ecto.Query

  require Logger

  alias Speechwave.Accounts.{User, UserConsent}
  alias Speechwave.DeletionLog
  alias Speechwave.Repo
  alias Speechwave.Talks.{Session, Talk}

  @history_days 30
  @onboarding_threshold_days 3

  @doc "Number of days of history returned by each metric's `history` list."
  def history_days, do: @history_days

  @doc "Account age (in days) below which an unconfirmed user is 'onboarding' rather than 'suspicious'."
  def onboarding_threshold_days, do: @onboarding_threshold_days

  @doc "Total, confirmed, unconfirmed, onboarding, and suspicious user counts, current and 30-day history."
  def user_categories(now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)
    cutoff = DateTime.add(now, -@history_days, :day)
    days = last_n_days(now, @history_days)

    total_current = Repo.aggregate(User, :count)
    confirmed_current = Repo.aggregate(confirmed_users_query(), :count)

    recent_signups =
      Repo.all(from(u in User, where: u.inserted_at >= ^cutoff, select: u.inserted_at))

    recent_confirmations = recent_confirmation_timestamps(cutoff)
    recent_confirmers = recent_confirmers(recent_confirmations)
    unconfirmed_now = Repo.all(from(u in unconfirmed_users_query(), select: u.inserted_at))

    total_history = history_from_baseline(total_current, recent_signups, days)

    confirmed_history =
      history_from_baseline(confirmed_current, Map.values(recent_confirmations), days)

    unconfirmed_history =
      Enum.zip_with(total_history, confirmed_history, fn {date, t}, {_date, c} ->
        {date, t - c}
      end)

    {onboarding_history, suspicious_history} =
      age_split_history(unconfirmed_now, recent_confirmers, days)

    %{
      total_users: metric(total_history),
      confirmed: metric(confirmed_history),
      unconfirmed: metric(unconfirmed_history),
      onboarding: metric(onboarding_history),
      suspicious: metric(suspicious_history)
    }
  end

  @doc "Pro, enterprise, and total marketing-email notification signup counts, current and 30-day history."
  def notification_signups(now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)
    cutoff = DateTime.add(now, -@history_days, :day)
    days = last_n_days(now, @history_days)

    pro_history = consent_history(days, cutoff, "pricing_pro")
    enterprise_history = consent_history(days, cutoff, "pricing_enterprise")

    total_history =
      Enum.zip_with(pro_history, enterprise_history, fn {date, p}, {_date, e} -> {date, p + e} end)

    %{
      pro_signups: metric(pro_history),
      enterprise_signups: metric(enterprise_history),
      total_signups: metric(total_history)
    }
  end

  @doc """
  How many suspicious users the reaper deleted on each of the last 30 UTC
  days, as `{:ok, [{Date.t(), count}]}`, oldest first, with zero-filled days.

  Reads `DeletionLog.deletions_by_source/0`, so it counts only rows with
  source `:suspicious` (self-service and inactive deletions are ignored),
  includes rows whose `user_id` has been scrubbed, and ignores rows outside
  the window. A missing log file reads as no deletions and is not created.

  Returns `{:error, :unreadable}` when the log cannot be read (a corrupt file,
  or one locked by a writer), so the caller can tell that apart from "no
  deletions". The failure is logged as a warning.
  """
  def suspicious_deletions(now \\ DateTime.utc_now()) do
    days = last_n_days(DateTime.truncate(now, :second), @history_days)

    case read_deletions() do
      {:ok, rows} ->
        per_day =
          for {deleted_at, :suspicious} <- rows, reduce: %{} do
            acc -> Map.update(acc, DateTime.to_date(deleted_at), 1, &(&1 + 1))
          end

        {:ok, Enum.map(days, fn day -> {day, Map.get(per_day, day, 0)} end)}

      :error ->
        {:error, :unreadable}
    end
  end

  # The strip is a side note on the Suspicious Users card, so a log that cannot
  # be read right now must not take down the whole stats page. `DeletionLog`
  # raises on a failed read, hence the rescue; the caller shows a message.
  defp read_deletions do
    {:ok, DeletionLog.deletions_by_source()}
  rescue
    error ->
      Logger.warning("[Stats] Could not read the deletion log: #{Exception.message(error)}")
      :error
  end

  defp consent_history(days, cutoff, source) do
    current_total =
      Repo.aggregate(
        from(c in UserConsent,
          where: c.consent_type == "marketing_email" and c.source == ^source and c.granted == true
        ),
        :count
      )

    recent_changes =
      Repo.all(
        from c in UserConsent,
          where:
            c.consent_type == "marketing_email" and c.source == ^source and
              ((not is_nil(c.granted_at) and c.granted_at >= ^cutoff) or
                 (not is_nil(c.revoked_at) and c.revoked_at >= ^cutoff)),
          select: {c.granted, c.granted_at, c.revoked_at}
      )

    Enum.map(days, fn day ->
      day_cutoff = day_end(day)
      {day, current_total + consent_adjustment(recent_changes, day_cutoff)}
    end)
  end

  defp consent_adjustment(recent_changes, day_cutoff) do
    Enum.reduce(recent_changes, 0, fn {granted, granted_at, revoked_at}, acc ->
      active_then = consent_active_as_of?(granted_at, revoked_at, day_cutoff)
      acc + consent_delta(granted, active_then)
    end)
  end

  defp consent_delta(true, false), do: -1
  defp consent_delta(false, true), do: 1
  defp consent_delta(_granted, _active_then), do: 0

  # Reconstructs whether a consent row was active as of `day_cutoff`, based on
  # its most recent grant/revoke cycle only. `grant_consent/3`/`revoke_consent/2`
  # overwrite `granted_at`/`revoked_at` on each cycle rather than keeping full
  # history, so a user who has toggled consent more than once within the
  # history window will have earlier cycles overwritten — repeated toggling
  # can undercount very old activity.
  #
  # Separately: `consent_history/3` groups by the row's CURRENT `source`. If a
  # user grants via one source (e.g. "pricing_pro") and later re-triggers a
  # fresh "notify me" click on a different source while already granted,
  # `grant_consent/3` updates only `source` — `granted_at` is untouched. That
  # row then vanishes from the old source's history entirely and appears in
  # the new source's history backdated to the original `granted_at`,
  # misattributing which plan they were interested in during the earlier
  # period. `total_signups` (pro + enterprise combined) stays accurate
  # throughout regardless — only the pro/enterprise split is affected. This is
  # an accepted limitation, not a bug to fix: this dashboard tracks new
  # notification-interest signups, not a full source-change audit log.
  defp consent_active_as_of?(granted_at, revoked_at, day_cutoff) do
    not is_nil(granted_at) and DateTime.compare(granted_at, day_cutoff) != :gt and
      (is_nil(revoked_at) or DateTime.compare(revoked_at, day_cutoff) == :gt)
  end

  @doc "Talk, talk-with-sessions, and session counts, current and 30-day history."
  def talk_activity(now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)
    cutoff = DateTime.add(now, -@history_days, :day)
    days = last_n_days(now, @history_days)

    talks_current = Repo.aggregate(Talk, :count)
    sessions_current = Repo.aggregate(Session, :count)

    talks_with_sessions_current =
      Repo.aggregate(
        from(t in Talk,
          as: :talk,
          where: exists(from(s in Session, where: s.talk_id == parent_as(:talk).id, select: 1))
        ),
        :count
      )

    recent_talks =
      Repo.all(from(t in Talk, where: t.inserted_at >= ^cutoff, select: t.inserted_at))

    recent_sessions =
      Repo.all(from(s in Session, where: s.inserted_at >= ^cutoff, select: s.inserted_at))

    recent_first_sessions =
      Repo.all(
        from s in Session,
          group_by: s.talk_id,
          having: min(s.inserted_at) >= ^cutoff,
          select: min(s.inserted_at)
      )

    talks_history = history_from_baseline(talks_current, recent_talks, days)
    sessions_history = history_from_baseline(sessions_current, recent_sessions, days)

    talks_with_sessions_history =
      history_from_baseline(talks_with_sessions_current, recent_first_sessions, days)

    %{
      talks: metric(talks_history),
      talks_with_sessions: metric(talks_with_sessions_history),
      sessions: metric(sessions_history)
    }
  end

  @metric_order [
    :total_users,
    :confirmed,
    :unconfirmed,
    :onboarding,
    :suspicious,
    :pro_signups,
    :enterprise_signups,
    :total_signups,
    :talks,
    :talks_with_sessions,
    :sessions
  ]

  @doc """
  All 11 dashboard metrics, in display order, as `[{key, metric}, ...]`.

  The `:suspicious` metric additionally has a `:deletions` key (see
  `suspicious_deletions/1`); the others do not.
  """
  def dashboard(now \\ DateTime.utc_now()) do
    metrics =
      user_categories(now)
      |> Map.merge(notification_signups(now))
      |> Map.merge(talk_activity(now))
      |> Map.update!(:suspicious, &Map.put(&1, :deletions, suspicious_deletions(now)))

    Enum.map(@metric_order, fn key -> {key, Map.fetch!(metrics, key)} end)
  end

  defp confirmed_users_query do
    from u in User, where: not is_nil(u.confirmed_at)
  end

  defp unconfirmed_users_query do
    from u in User, where: is_nil(u.confirmed_at)
  end

  defp recent_confirmation_timestamps(cutoff) do
    Repo.all(from u in User, where: u.confirmed_at >= ^cutoff, select: {u.id, u.confirmed_at})
    |> Map.new()
  end

  # Fetches inserted_at for users who confirmed within the history window, so
  # `age_split_history/3` can determine what age bucket they were in on days
  # before they confirmed.
  defp recent_confirmers(recent_confirmations) do
    user_ids = Map.keys(recent_confirmations)

    inserted_ats =
      Repo.all(from(u in User, where: u.id in ^user_ids, select: {u.id, u.inserted_at}))
      |> Map.new()

    Enum.map(recent_confirmations, fn {user_id, confirmed_at} ->
      %{inserted_at: Map.fetch!(inserted_ats, user_id), confirmed_at: confirmed_at}
    end)
  end

  # For each day, the "still unconfirmed as of that day" population is:
  #   - users who are unconfirmed today, who already existed by that day, plus
  #   - users who confirmed later (within the window) but hadn't yet as of that day.
  # This exactly reconstructs the unconfirmed set for any day in the window
  # without needing to touch the full users table (see stats_test.exs for the
  # invariant this maintains: onboarding + suspicious == unconfirmed, every day).
  defp age_split_history(unconfirmed_now, recent_confirmers, days) do
    Enum.map(days, fn day ->
      day_cutoff = day_end(day)

      still_unconfirmed =
        Enum.filter(unconfirmed_now, &(DateTime.compare(&1, day_cutoff) != :gt))

      not_yet_confirmed =
        recent_confirmers
        |> Enum.filter(fn %{inserted_at: ia, confirmed_at: ca} ->
          DateTime.compare(ia, day_cutoff) != :gt and DateTime.compare(ca, day_cutoff) == :gt
        end)
        |> Enum.map(& &1.inserted_at)

      ages = still_unconfirmed ++ not_yet_confirmed

      onboarding_count =
        Enum.count(ages, &(DateTime.diff(day_cutoff, &1, :day) < @onboarding_threshold_days))

      {{day, onboarding_count}, {day, length(ages) - onboarding_count}}
    end)
    |> Enum.unzip()
  end

  # Reconstructs a daily history by subtracting, from `current_total`, the
  # count of `recent_event_timestamps` that happened after each day's end.
  defp history_from_baseline(current_total, recent_event_timestamps, days) do
    Enum.map(days, fn day ->
      day_cutoff = day_end(day)

      count_after =
        Enum.count(recent_event_timestamps, &(DateTime.compare(&1, day_cutoff) == :gt))

      {day, current_total - count_after}
    end)
  end

  defp metric(history) do
    {_date, current} = List.last(history)
    %{current: current, history: history}
  end

  defp last_n_days(now, n) do
    today = DateTime.to_date(now)
    for offset <- (n - 1)..0//-1, do: Date.add(today, -offset)
  end

  defp day_end(date), do: DateTime.new!(date, ~T[23:59:59], "Etc/UTC")
end
