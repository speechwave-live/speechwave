defmodule SpeechwaveWeb.ReactionChannel do
  @moduledoc false
  # Phoenix Channel that gives the speaker's slide controller a WebSocket
  # connection authenticated by API key on join. Handles starting/stopping
  # sessions, broadcasting slide-change events to the audience topic, reporting
  # them to Speechwave.Polls, sending the Talk's Polls, ✨ for first Votes and
  # Poll results to extensions that support Polls, and enforcing the monthly
  # full-session limit.
  #
  # Audience size limits are NOT handled here (see Speechwave.ParticipantPlaces).
  # The only connection limit here is an account-sharing guardrail: one user
  # may have at most @max_extension_connections extension connections open at
  # the same time, across all of their talks (see
  # SpeechwaveWeb.ExtensionConnections).
  use Phoenix.Channel

  alias Speechwave.Accounts
  alias Speechwave.CurrentSlides
  alias Speechwave.DatabaseBusy
  alias Speechwave.Plans
  alias Speechwave.Polls
  alias Speechwave.Polls.ResultsDrawing
  alias Speechwave.ReactionBatcher
  alias Speechwave.Talks
  alias SpeechwaveWeb.ExtensionConnections
  alias SpeechwaveWeb.Presence

  require Logger

  @max_extension_connections 3

  # How long to collect Votes before sending changed results, and how long to
  # wait before trying again when the database is busy.
  @collect_votes_ms 250
  @retry_ms 1_000

  def join("reactions:" <> slug, %{"api_key" => api_key} = params, socket) do
    case Speechwave.ApiVersion.fetch(params) do
      {:ok, api_version} ->
        case authorize_join(slug, api_key) do
          {:ok, talk, user} ->
            Phoenix.PubSub.subscribe(
              Speechwave.PubSub,
              SpeechwaveWeb.UserAuth.extension_disconnect_topic(user.id)
            )

            :telemetry.execute([:speechwave, :api_version, :join], %{count: 1}, %{
              api_version: api_version
            })

            send(self(), :after_join)

            supports_polls? = supports_polls?(params)
            reply = user |> join_payload() |> put_polls(talk, supports_polls?)

            {:ok, Speechwave.ApiVersion.join_reply(reply, api_version),
             assign(socket,
               talk: talk,
               user: user,
               api_version: api_version,
               supports_polls?: supports_polls?,
               # What this browser is showing, which needn't be the slide last
               # reported for the Talk: another browser may be presenting too.
               # It is nil until the first report.
               slide: nil,
               slide_aspect: nil,
               matching_poll_id: nil,
               # The Poll whose results this browser has on that slide, or nil. It
               # may still have some from before it lost an earlier connection.
               drawn_poll: :unknown,
               # Results equal to these aren't sent again.
               sent_results: nil,
               results_timer: nil
             )}

          {:error, reason} ->
            reject_join(reason, api_version)
        end

      {:error, {:unsupported, declared}} ->
        reject_join("unsupported_api_version", declared)
    end
  end

  def join("reactions:" <> _slug, _params, _socket) do
    {:error, %{reason: "unauthorized"}}
  end

  defp authorize_join(slug, api_key) do
    with {:talk, %Talks.Talk{} = talk} <- {:talk, Talks.get_talk_by_slug(slug)},
         {:user, %Accounts.User{} = user} <- {:user, Accounts.get_user_by_api_key(api_key)},
         {:owner, true} <- {:owner, talk.user_id == user.id},
         {:capacity, true} <- {:capacity, under_connection_limit?(user)} do
      {:ok, talk, user}
    else
      {:talk, nil} -> {:error, "not_found"}
      {:user, nil} -> {:error, "unauthorized"}
      {:owner, false} -> {:error, "unauthorized"}
      {:capacity, false} -> {:error, "connection_limit_reached"}
    end
  end

  # Every rejected join logs the API version the client declared. The value is
  # client-controlled, so it is inspected and truncated before logging.
  defp reject_join(reason, declared_version) do
    declared = declared_version |> inspect() |> String.slice(0, 50)
    Logger.warning("Reaction channel join rejected: #{reason} (api_version #{declared})")
    {:error, %{reason: wire_reason(reason, declared_version)}}
  end

  # Translates a canonical reason for the client's version. A client whose
  # declared version was rejected has no translation, so it gets the canonical
  # string (the only reason it can receive is `unsupported_api_version`).
  defp wire_reason("unsupported_api_version" = reason, version)
       when version not in [1, 2],
       do: reason

  defp wire_reason(reason, version), do: Speechwave.ApiVersion.refusal_reason(reason, version)

  defp refuse(socket, reason),
    do: {:reply, {:error, %{reason: wire_reason(reason, socket.assigns.api_version)}}, socket}

  # Counts this user's live extension connections. This check and the later
  # ExtensionConnections.track in :after_join are not atomic, so two joins that arrive at
  # the same instant can both pass. That is acceptable: the limit is a soft
  # guardrail against account sharing, not a billing boundary.
  defp under_connection_limit?(user) do
    ExtensionConnections.count(user) < @max_extension_connections
  end

  defp join_payload(user) do
    tuning = Speechwave.ExtensionTuning.current()

    # Canonical key names; ApiVersion.join_reply/2 translates them per version.
    %{
      settings: %{
        reaction_overlay_size_percent:
          user.reaction_overlay_size_percent || tuning.default_reaction_overlay_size_percent,
        fireworks_enabled: user.fireworks_enabled
      },
      tuning: tuning
    }
  end

  defp supports_polls?(%{"supports" => supports}) when is_list(supports), do: "polls" in supports
  defp supports_polls?(_params), do: false

  # Only an extension that says it supports Polls is told about them. Others
  # keep working for Reactions.
  defp put_polls(reply, talk, true) do
    # Subscribes before reading, so a change in between isn't missed.
    Polls.subscribe_to_changes(talk.id)
    Polls.subscribe_to_open_poll(talk.id)
    Polls.subscribe_to_votes(talk.id)
    ReactionBatcher.subscribe_to_new_votes(talk.slug)

    reply
    |> Map.put(:polls, Polls.list_poll_titles(talk.id))
    |> put_in([:tuning, :votes_interval_ms], ReactionBatcher.tick_ms())
  end

  defp put_polls(reply, _talk, false), do: reply

  def handle_info(:polls_changed, socket) do
    push(socket, "polls_changed", %{polls: Polls.list_poll_titles(socket.assigns.talk.id)})
    {:noreply, socket}
  end

  def handle_info(%Phoenix.Socket.Broadcast{event: "new_votes", payload: payload}, socket) do
    push(socket, "new_votes", payload)
    {:noreply, socket}
  end

  # Every slide report leads to this message, including this browser's own, and so
  # does every start and end of a Session.
  def handle_info({:open_poll_changed, _poll}, socket), do: {:noreply, update_results(socket)}

  def handle_info(:votes_changed, socket),
    do: {:noreply, update_results_later(socket, @collect_votes_ms)}

  def handle_info(:update_results, socket),
    do: {:noreply, socket |> assign(:results_timer, nil) |> update_results()}

  def handle_info(:after_join, socket) do
    {:ok, _} =
      Presence.track(socket, "anon:#{inspect(self())}", %{
        joined_at: System.system_time(:second)
      })

    # Track this connection under the user too, so the join check can count
    # connections across all of the user's talks, and the Speaker's pages can
    # warn about an extension that is too old for Polls.
    %{user: user, talk: talk, supports_polls?: supports_polls?} = socket.assigns
    {:ok, _} = ExtensionConnections.track(user, talk, supports_polls?)

    {:noreply, socket}
  end

  def handle_info(%Phoenix.Socket.Broadcast{event: "disconnect"}, socket) do
    {:stop, :normal, socket}
  end

  def handle_in("start_session", _payload, socket) do
    talk = socket.assigns.talk
    user = socket.assigns.user
    scope = %Speechwave.Accounts.Scope{user: user}
    full_count = Talks.count_full_sessions_this_month(scope)

    case Plans.check(:full_sessions_per_month, user.plan, full_count) do
      :ok ->
        case Talks.start_session(talk) do
          {:ok, session} ->
            {:reply, {:ok, %{session_id: session.id, label: session.label}}, socket}

          {:error, _changeset} ->
            refuse(socket, "failed")
        end

      {:error, :limit_reached} ->
        refuse(socket, "monthly_session_limit_reached")
    end
  end

  def handle_in("stop_session", %{"session_id" => session_id}, socket) do
    case Talks.get_session(session_id) do
      nil ->
        refuse(socket, "not_found")

      %{ended_at: ended_at} when not is_nil(ended_at) ->
        # It expired or was replaced. Forget the slide for Reactions too, unless
        # a newer Session is running and still needs it.
        talk = socket.assigns.talk
        if is_nil(Talks.get_active_session(talk.id)), do: CurrentSlides.clear(talk.id)
        {:reply, :ok, socket}

      %{talk_id: talk_id} = session when talk_id == socket.assigns.talk.id ->
        {:ok, _} = Talks.stop_session(session)
        # The extension may stay connected without ever reporting that it left
        # its last slide, so don't carry that slide into the next Session's
        # Reactions.
        CurrentSlides.clear(talk_id)
        {:reply, :ok, socket}

      _session ->
        refuse(socket, "unauthorized")
    end
  end

  # An extension that supports Polls also sends `slide_aspect`, the slide's
  # shape, which the results of a Poll are drawn to fit.
  def handle_in("slide_changed", %{"slide" => slide} = payload, socket)
      when is_integer(slide) and slide >= 0 do
    talk = socket.assigns.talk

    socket =
      socket
      |> put_slide(slide)
      |> assign(
        slide_aspect: payload["slide_aspect"],
        matching_poll_id: matching_poll_id(payload),
        # Sends the results again even if the slide is the same. Another tab may
        # be reporting it, with nothing drawn yet.
        sent_results: nil
      )

    # Store before broadcasting. TalkLive subscribes before it reads the stored
    # slide, so a Participant joining right now gets the new number either way.
    CurrentSlides.put(talk.id, slide, self(), socket.assigns.matching_poll_id)

    SpeechwaveWeb.Endpoint.broadcast!(
      "slides:#{talk.slug}",
      "slide_changed",
      %{slide: slide}
    )

    Polls.update_open_poll(talk.id)
    {:reply, :ok, socket}
  end

  def handle_in("slide_changed", _payload, socket) do
    {:reply, :ok, socket}
  end

  defp put_slide(%{assigns: %{slide: slide}} = socket, slide), do: socket
  defp put_slide(%{assigns: %{slide: nil}} = socket, slide), do: assign(socket, :slide, slide)

  # The extension removes the results itself when the Speaker leaves the slide.
  defp put_slide(socket, slide), do: assign(socket, slide: slide, drawn_poll: nil)

  defp update_results(%{assigns: %{slide: slide}} = socket) when slide in [nil, 0], do: socket

  # If the database is busy, the slide stays as it is until it can answer.
  defp update_results(%{assigns: assigns} = socket) do
    result =
      DatabaseBusy.rescue_busy("Poll results not read", fn ->
        Polls.results_to_show(
          assigns.talk.id,
          assigns.slide,
          assigns.matching_poll_id,
          assigns.drawn_poll
        )
      end)

    case result do
      {:error, :db_busy} -> update_results_later(socket, @retry_ms)
      {:draw, poll, votes} -> draw_results(socket, poll, votes)
      :remove -> remove_results(socket)
      :keep -> socket
    end
  end

  defp draw_results(%{assigns: %{slide: slide, slide_aspect: aspect}} = socket, poll, votes) do
    results = poll |> ResultsDrawing.draw(votes, aspect) |> Map.put(:slide, slide)
    if results != socket.assigns.sent_results, do: push(socket, "poll_results", results)
    assign(socket, drawn_poll: poll, sent_results: results)
  end

  defp remove_results(%{assigns: %{drawn_poll: nil}} = socket), do: socket

  defp remove_results(socket) do
    push(socket, "poll_results", %{slide: socket.assigns.slide, image: nil})
    assign(socket, drawn_poll: nil, sent_results: nil)
  end

  # Does nothing if an update is already on its way.
  defp update_results_later(%{assigns: %{results_timer: nil}} = socket, ms),
    do: assign(socket, :results_timer, Process.send_after(self(), :update_results, ms))

  defp update_results_later(socket, _ms), do: socket

  # Anything but a whole number that fits in the database counts as no match.
  # Whether the Poll belongs to the Talk is checked when it would open.
  defp matching_poll_id(%{"poll_id" => id}) when id in 1..0x7FFFFFFFFFFFFFFF, do: id
  defp matching_poll_id(_payload), do: nil
end
