defmodule SpeechwaveWeb.TalkLive do
  use SpeechwaveWeb, :live_view

  alias Speechwave.{
    CurrentSlides,
    ParticipantPlaces,
    Plans,
    Polls,
    ReactionCooldown,
    Reactions,
    Talks
  }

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
        current_slide: 0,
        open_poll: nil
      )

    if place == :held and connected?(socket),
      do: {:ok, subscribe(socket)},
      else: {:ok, socket}
  end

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

  def handle_info(
        %Phoenix.Socket.Broadcast{event: "open_poll_changed", payload: %{poll: poll}},
        socket
      ) do
    {:noreply, assign(socket, :open_poll, poll)}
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

  # Subscribes first and reads the current slide and open Poll second, so a
  # change that lands in between arrives as a message instead of being missed.
  defp subscribe(%{assigns: %{talk: talk}} = socket) do
    # Not `reactions:<slug>`: that topic carries one message per tap and is for
    # the speaker's extension. Participant pages get the batched stream instead.
    Phoenix.PubSub.subscribe(Speechwave.PubSub, "audience:#{talk.slug}")
    Phoenix.PubSub.subscribe(Speechwave.PubSub, "slides:#{talk.slug}")

    assign(socket,
      current_slide: CurrentSlides.get(talk.id),
      open_poll: Polls.open_poll(talk.id)
    )
  end

  # Either every option has text or none does.
  defp typed_answers?(%{options: options}), do: Enum.any?(options, & &1.text)

  attr :poll, :map, required: true
  attr :typed?, :boolean, required: true

  # Typed answers get a full-width row each. Without them there is one tile per
  # letter, and the answers are only on the slide.
  defp poll_options(assigns) do
    ~H"""
    <div
      id="poll-options"
      role="group"
      aria-labelledby="poll-title"
      class={if(@typed?, do: "flex flex-col gap-2", else: "flex flex-wrap gap-3")}
    >
      <button
        :for={option <- @poll.options}
        id={"poll-option-#{option.id}"}
        type="button"
        class={[
          "rounded-lg border-2 border-hairline bg-canvas text-ink",
          if(@typed?,
            do: "flex min-h-14 items-center gap-4 px-4 py-2 text-left",
            else: "h-14 w-14 text-2xl font-semibold"
          )
        ]}
      >
        <span class={@typed? && "w-5 shrink-0 text-xl font-bold"}>
          {Polls.letter(option.position)}
        </span>
        <span :if={@typed?} class="min-w-0 flex-1 leading-snug break-words">{option.text}</span>
      </button>
    </div>
    <p id="poll-hint" class="mt-4 text-sm text-steel">
      {if @typed?, do: "Tap your answer", else: "Tap the letter of your answer on the slide"}
    </p>
    """
  end
end
