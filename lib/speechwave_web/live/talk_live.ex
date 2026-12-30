defmodule SpeechwaveWeb.TalkLive do
  use SpeechwaveWeb, :live_view

  alias Speechwave.{CurrentSlides, ParticipantPlaces, Plans, ReactionCooldown, Reactions, Talks}

  @uuid_format ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

  @emojis ["❤️", "😂", "👏", "🤯", "🎉", "😮", "🎯", "🔥", "💡"]

  # A place in the audience (the `:place` assign) is what entitles a visitor to the
  # reaction stream and to react. It moves through three states:
  #
  #   * `:pending` - a limited (free) plan, waiting for the browser's audience
  #     id. Nothing is subscribed yet, so the visitor receives nothing.
  #   * `:held` - the visitor has a place: subscribed and allowed to react.
  #     Unlimited plans start here and never touch ParticipantPlaces.
  #   * `:full` - the talk was full when the id arrived. The page shows the
  #     "This talk has reached its participant limit" panel instead of the reaction UI.
  def mount(%{"slug" => slug}, _session, socket) do
    case Talks.get_talk_with_owner(slug) do
      nil ->
        {:ok, redirect(socket, to: "/")}

      talk ->
        # A phone that stayed on the page through a deploy reconnects still
        # running the old JavaScript, whose emoji hook does not know the
        # `reactions_batch` event. Reloading the page fetches the new hook.
        # `static_changed?/1` is true only on a connected mount whose tracked
        # assets differ from the server's, so the reload cannot loop.
        if static_changed?(socket) do
          {:ok, redirect(socket, to: ~p"/t/#{talk.slug}")}
        else
          mount_talk(talk, socket)
        end
    end
  end

  defp mount_talk(talk, socket) do
    limit = Plans.limit(:participant_limit, talk.user.plan)
    place = if limit == :unlimited, do: :held, else: :pending

    socket =
      assign(socket,
        talk: talk,
        participant_limit: limit,
        place: place,
        emojis: @emojis,
        connection_id: socket.id,
        client_id: nil,
        current_slide: 0
      )

    if place == :held and connected?(socket),
      do: {:ok, subscribe(socket)},
      else: {:ok, socket}
  end

  # PROTOTYPE (issue #56), dev only. Never merge.
  @prototype Application.compile_env(:speechwave, :dev_routes, false)

  def handle_params(params, _uri, socket) do
    params = if @prototype, do: params, else: %{}
    {:noreply, SpeechwaveWeb.TalkLiveVotingPrototype.apply_params(params, socket)}
  end

  def handle_event("proto:" <> event, params, %{assigns: %{proto: %{}}} = socket),
    do: {:noreply, SpeechwaveWeb.TalkLiveVotingPrototype.event(event, params, socket)}

  # The browser sends a random UUID kept in localStorage so a reload or a
  # reconnect is still counted as the same person. It is accepted once per
  # connection and only if it looks like a UUID. The Reaction cooldown keeps using
  # `connection_id`, which a client cannot choose.
  #
  # The same event claims the visitor's place on a limited plan, once per
  # LiveView process. The place is keyed by a hash of the UUID so two tabs or
  # a reconnect share one place. A missing or malformed id still claims, keyed
  # by a hash of `socket.id`, so the visitor holds exactly one place rather
  # than being stuck in `:pending`.
  def handle_event("participant_key", params, socket) do
    socket =
      socket
      |> put_client_id(params)
      |> claim_place()

    {:noreply, socket}
  end

  # Pages opened before the rename still push the old event name. Remove this
  # clause once those pages have reloaded after a deploy.
  def handle_event("audience_id", params, socket),
    do: handle_event("participant_key", params, socket)

  def handle_event("react", _params, %{assigns: %{place: place}} = socket) when place != :held,
    do: {:noreply, socket}

  def handle_event("react", %{"emoji" => emoji}, socket) do
    if ReactionCooldown.allow?(socket.assigns.connection_id) do
      Reactions.record_reaction(
        socket.assigns.talk.id,
        emoji,
        socket.assigns.current_slide,
        socket.assigns.client_id
      )

      # Participant pages get this emoji in the next batch. The extension still
      # gets every tap on its own, on the `reactions:` topic.
      Speechwave.ReactionBatcher.add(socket.assigns.talk.slug, emoji)

      SpeechwaveWeb.Endpoint.broadcast!(
        "reactions:#{socket.assigns.talk.slug}",
        "new_reaction",
        %{emoji: emoji}
      )
    end

    {:noreply, socket}
  end

  def handle_info({:proto, _}, %{assigns: %{proto: nil}} = socket), do: {:noreply, socket}

  def handle_info({:proto, msg}, socket),
    do: {:noreply, SpeechwaveWeb.TalkLiveVotingPrototype.info(msg, socket)}

  # Taps reach Participant pages in batches from `Speechwave.ReactionBatcher`, one
  # message per tick, not one per reaction.
  def handle_info(
        %Phoenix.Socket.Broadcast{event: "reactions_batch", payload: %{emojis: emojis}},
        socket
      ) do
    {:noreply, push_event(socket, "reactions_batch", %{emojis: emojis})}
  end

  def handle_info(
        %Phoenix.Socket.Broadcast{event: "slide_changed", payload: %{slide: slide}},
        socket
      ) do
    {:noreply, assign(socket, :current_slide, slide)}
  end

  defp put_client_id(%{assigns: %{client_id: nil}} = socket, %{"id" => id})
       when is_binary(id) do
    if Regex.match?(@uuid_format, id),
      do: assign(socket, :client_id, String.downcase(id)),
      else: socket
  end

  defp put_client_id(socket, _params), do: socket

  defp claim_place(%{assigns: %{place: :pending, talk: talk}} = socket) do
    key = place_key(socket.assigns.client_id || socket.id)

    case ParticipantPlaces.claim(talk.id, socket.assigns.participant_limit, key, self()) do
      :ok ->
        socket |> subscribe() |> assign(:place, :held)

      {:error, :full} ->
        # Only the first turn-away of a session is stored. Once the time is
        # set, later turn-aways skip the write entirely.
        session = Talks.get_active_session(talk.id)

        if session && is_nil(session.participant_limit_hit_at),
          do: Talks.record_participant_limit_hit(session)

        assign(socket, :place, :full)
    end
  end

  defp claim_place(socket), do: socket

  # ParticipantPlaces only needs a stable key per person, not the id itself, so
  # it gets a SHA-256 of it. The raw id then never reaches the server's
  # state, its call messages or a crash report. The same id always hashes to
  # the same key, so two tabs and reconnects still share one place.
  defp place_key(id), do: :crypto.hash(:sha256, id) |> Base.encode16(case: :lower)

  # Subscribes first and reads the current slide second, so a slide change that
  # lands in between arrives as a message instead of being missed.
  defp subscribe(%{assigns: %{talk: talk}} = socket) do
    # Not `reactions:<slug>`: that topic carries one message per tap and is for
    # the speaker's extension. Participant pages get the batched stream instead.
    Phoenix.PubSub.subscribe(Speechwave.PubSub, "audience:#{talk.slug}")
    Phoenix.PubSub.subscribe(Speechwave.PubSub, "slides:#{talk.slug}")

    assign(socket, :current_slide, CurrentSlides.get(talk.id))
  end
end
