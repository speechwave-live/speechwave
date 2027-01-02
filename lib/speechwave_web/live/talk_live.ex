defmodule SpeechwaveWeb.TalkLive do
  use SpeechwaveWeb, :live_view

  alias Speechwave.{
    CurrentSlides,
    DatabaseBusy,
    ParticipantPlaces,
    Plans,
    Polls,
    ReactionCooldown,
    Reactions,
    Talks
  }

  @uuid_format ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

  @emojis ["❤️", "😂", "👏", "🤯", "🎉", "😮", "🎯", "🔥", "💡"]

  # How long to wait before asking a busy database again.
  @retry_ms 1_000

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
        open_poll: nil,
        # The id of the option this Participant has voted for in the open Poll.
        voted_option_id: nil,
        # True while the page asks the Participant to tap their answer again.
        vote_failed?: false,
        # An option the browser voted for without hearing back, until it's known
        # whether that Vote was saved.
        unsaved_vote: nil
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
  #
  # Only now is it known whose Vote to show. If the connection dropped before the
  # browser heard that a Vote was saved, it sends that option as `unsaved_vote`.
  def handle_event("participant_key", params, socket) do
    socket =
      socket
      |> put_client_id(params)
      |> claim_place()
      |> assign(:unsaved_vote, params["unsaved_vote"])
      |> load_vote()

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

  # Only an option of the Poll on the page can be meant. Whether that Poll is
  # still open is checked as the Vote is saved.
  def handle_event(
        "vote",
        %{"option-id" => id},
        %{assigns: %{place: :held, open_poll: %{} = poll}} = socket
      ) do
    case find_option(poll, id) do
      nil -> {:noreply, socket}
      option -> {:noreply, cast_vote(socket, option.id)}
    end
  end

  def handle_event("vote", _params, socket), do: {:noreply, socket}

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
    {:noreply, put_open_poll(socket, poll)}
  end

  # The database was too busy to say which Poll is open or what the Participant
  # voted.
  def handle_info(:retry_open_poll, socket),
    do: {:noreply, socket |> load_open_poll() |> load_vote()}

  # Every slide report sends this, so often it's the Poll already on the page.
  defp put_open_poll(%{assigns: %{open_poll: %{id: id}}} = socket, %{id: id} = poll),
    do: assign(socket, :open_poll, poll)

  # A reopened Poll has this Participant's earlier Vote. Every page in the room
  # reads its own, but that is one small read, less than the Vote that follows.
  defp put_open_poll(socket, poll) do
    socket
    |> assign(open_poll: poll, voted_option_id: nil, vote_failed?: false)
    |> load_vote()
  end

  defp load_vote(%{assigns: %{open_poll: nil}} = socket), do: socket

  defp load_vote(%{assigns: %{open_poll: poll}} = socket) do
    case Polls.fetch_voted_option_id(poll, participant_id(socket)) do
      {:ok, id} -> socket |> assign(:voted_option_id, id) |> check_unsaved_vote()
      {:error, :db_busy} -> retry_later(socket)
    end
  end

  defp check_unsaved_vote(%{assigns: %{unsaved_vote: nil}} = socket), do: socket

  defp check_unsaved_vote(%{assigns: assigns} = socket) do
    option = find_option(assigns.open_poll, assigns.unsaved_vote)
    failed? = option != nil and option.id != assigns.voted_option_id
    assign(socket, vote_failed?: failed?, unsaved_vote: nil)
  end

  defp load_open_poll(%{assigns: %{talk: talk}} = socket) do
    case DatabaseBusy.rescue_busy("open Poll not read", fn -> Polls.get_open_poll(talk.id) end) do
      {:error, :db_busy} -> retry_later(socket)
      poll -> assign(socket, :open_poll, poll)
    end
  end

  defp retry_later(socket) do
    Process.send_after(self(), :retry_open_poll, @retry_ms)
    socket
  end

  defp find_option(poll, id), do: Enum.find(poll.options, &(to_string(&1.id) == id))

  defp cast_vote(socket, option_id) do
    case Polls.cast_vote(socket.assigns.talk.id, option_id, participant_id(socket)) do
      {:ok, _vote} ->
        assign(socket, voted_option_id: option_id, vote_failed?: false, unsaved_vote: nil)

      {:error, :not_open} ->
        socket

      {:error, :db_busy} ->
        assign(socket, :vote_failed?, true)
    end
  end

  # The same fallback as for a Place, so that every Vote has a key.
  defp participant_id(%{assigns: assigns}), do: assigns.client_id || assigns.connection_id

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

    socket |> assign(:current_slide, CurrentSlides.get(talk.id)) |> load_open_poll()
  end

  attr :poll, :map, required: true
  attr :typed?, :boolean, required: true
  attr :voted_option_id, :integer, required: true
  attr :vote_failed?, :boolean, required: true

  # Typed answers get a full-width row each. Without them there is one tile per
  # letter, and the answers are only on the slide.
  #
  # LiveView marks a tapped button with a class until the server answers, which
  # is what shows an option as waiting.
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
        phx-click="vote"
        phx-value-option-id={option.id}
        aria-pressed={to_string(option.id == @voted_option_id)}
        class={[
          "rounded-lg border-2 transition-colors",
          "phx-click-loading:border-dashed phx-click-loading:border-ink motion-safe:phx-click-loading:animate-pulse",
          if(option.id == @voted_option_id,
            do: "border-ink bg-ink text-canvas",
            else: "border-hairline bg-canvas text-ink"
          ),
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
        <.icon
          :if={@typed? and option.id == @voted_option_id}
          name="hero-check"
          class="size-5 shrink-0"
        />
      </button>
    </div>
    <p id="poll-hint" class="mt-4 text-sm text-steel">
      {poll_hint(Enum.find(@poll.options, &(&1.id == @voted_option_id)), @typed?)}
    </p>
    <%!-- The ParticipantKey hook also shows this, while there is no connection. --%>
    <p
      id="vote-failed"
      role="alert"
      hidden={!@vote_failed?}
      class="mt-2 text-sm font-medium text-red-700"
    >
      Your vote didn't go through. Tap your answer again.
    </p>
    """
  end

  defp poll_hint(nil, true), do: "Tap your answer"
  defp poll_hint(nil, false), do: "Tap the letter of your answer on the slide"

  defp poll_hint(voted, _typed?),
    do: "You voted #{Polls.letter(voted.position)}. You can change it while the poll is open."
end
