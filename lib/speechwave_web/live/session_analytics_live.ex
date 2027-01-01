defmodule SpeechwaveWeb.SessionAnalyticsLive do
  use SpeechwaveWeb, :live_view

  alias Speechwave.{Reactions, Talks}

  def mount(%{"id" => id} = params, _session, socket) do
    session_id =
      case Integer.parse(id) do
        {n, ""} -> n
        _ -> nil
      end

    case session_id && Talks.get_session(session_id) do
      nil ->
        {:ok, redirect(socket, to: "/dashboard")}

      session ->
        talk = Talks.get_talk!(socket.assigns.current_scope, session.talk_id)
        totals = Reactions.slide_reaction_totals(session.id)
        by_slide = group_by_slide(totals)

        other_sessions =
          Talks.list_sessions(talk.id)
          |> Enum.reject(fn %{session: s} -> s.id == session.id end)

        compare_session = resolve_compare_session(params, talk)

        {:ok,
         assign(socket,
           session: session,
           talk: talk,
           by_slide: by_slide,
           total_reactions: Reactions.count_reactions(session.id),
           reacting_participants: Reactions.count_reacting_participants(session.id),
           slide_reacting_participants: Reactions.slide_reacting_participant_counts(session.id),
           timeline: Reactions.timeline(session),
           top_slide: top_slide(by_slide),
           top_emoji: top_emoji(by_slide),
           other_sessions: other_sessions,
           comparison: comparison(session, by_slide, compare_session)
         )}
    end
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  # How long after the session began the participant limit was hit, in words:
  # "less than a minute", "23 minutes", "1 hour 5 minutes". Whole minutes are
  # floored, and a hit time before the start (clock skew) counts as zero.
  def limit_hit_after(started_at, hit_at) do
    seconds = max(DateTime.diff(hit_at, started_at, :second), 0)
    duration_words(div(seconds, 60))
  end

  defp duration_words(0), do: "less than a minute"
  defp duration_words(minutes) when minutes < 60, do: pluralize(minutes, "minute")

  defp duration_words(minutes) do
    hours = pluralize(div(minutes, 60), "hour")

    case rem(minutes, 60) do
      0 -> hours
      rest -> "#{hours} #{pluralize(rest, "minute")}"
    end
  end

  defp pluralize(1, unit), do: "1 #{unit}"
  defp pluralize(n, unit), do: "#{n} #{unit}s"

  # Only sessions of the same talk can be compared. The talk was already
  # loaded through the current scope, so this also keeps other users'
  # sessions out.
  defp resolve_compare_session(%{"other_id" => other_id}, talk) do
    with {n, ""} <- Integer.parse(other_id),
         %{talk_id: talk_id} = other when talk_id == talk.id <- Talks.get_session(n) do
      other
    else
      _ -> nil
    end
  end

  defp resolve_compare_session(_, _talk), do: nil

  # The two compared Sessions with their reactions by slide, or nil when there
  # is nothing to compare. The earlier Session always comes first, whichever
  # one the page was opened from. Start times are whole seconds, so the id
  # settles a tie.
  defp comparison(_session, _by_slide, nil), do: nil

  defp comparison(session, by_slide, other) do
    other_by_slide = group_by_slide(Reactions.slide_reaction_totals(other.id))

    Enum.sort_by(
      [%{session: session, by_slide: by_slide}, %{session: other, by_slide: other_by_slide}],
      fn %{session: s} -> {DateTime.to_unix(s.started_at), s.id} end
    )
  end

  # Screen-reader summary of the reaction timeline, for example
  # "Reaction timeline: 14 reactions, busiest at 3:20". The busiest time is
  # the start of the peak bucket, counted from the session start.
  defp timeline_label(%{counts: counts, peak: peak, bucket_seconds: bucket_seconds}) do
    total = Enum.sum(counts)
    noun = if total == 1, do: "reaction", else: "reactions"
    "Reaction timeline: #{total} #{noun}, busiest at #{clock(peak.index * bucket_seconds)}"
  end

  # Seconds as m:ss, matching the chart's x-axis labels (75 -> "1:15").
  defp clock(seconds) do
    minutes = div(seconds, 60)
    secs = rem(seconds, 60) |> Integer.to_string() |> String.pad_leading(2, "0")
    "#{minutes}:#{secs}"
  end

  # Slide with the most reactions as `{slide_number, count}`. General reactions
  # are stored as slide 0 (sent without slide tracking), so they are not a real
  # slide and are left out. Ties go to the lowest slide number.
  defp top_slide(by_slide) do
    by_slide
    |> Enum.reject(fn {slide, _} -> slide == 0 end)
    |> Enum.map(fn {slide, entries} -> {slide, entries |> Enum.map(& &1.count) |> Enum.sum()} end)
    |> Enum.min_by(fn {slide, count} -> {-count, slide} end, fn -> nil end)
  end

  # Most frequent emoji across all slides as `{emoji, count}`. Ties are broken
  # by the emoji string so the result is stable between renders.
  defp top_emoji(by_slide) do
    by_slide
    |> Map.values()
    |> List.flatten()
    |> Enum.group_by(& &1.emoji, & &1.count)
    |> Enum.map(fn {emoji, counts} -> {emoji, Enum.sum(counts)} end)
    |> Enum.min_by(fn {emoji, count} -> {-count, emoji} end, fn -> nil end)
  end

  defp group_by_slide(totals) do
    totals
    |> Enum.group_by(& &1.slide_number)
    |> Map.new(fn {slide, entries} ->
      {slide, Enum.map(entries, &%{emoji: &1.emoji, count: &1.count})}
    end)
  end
end
