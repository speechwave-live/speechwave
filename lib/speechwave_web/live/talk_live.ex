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

  # How long "Poll closed" stays below the emoji.
  @poll_closed_ms 6_000

  # A place in the audience (the `:place` assign) is what entitles a visitor to the
  # reaction stream and to react. It moves through three states:
  #
  #   * `:pending` - a limited (free) plan, waiting for the browser's audience
  #     id. Nothing is subscribed yet, so the visitor receives nothing. The page
  #     does show an open Poll, which can't be voted in yet.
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
        unsaved_vote: nil,
        # What a screen reader is told about the Poll and this Participant's own Vote.
        announcement: "",
        # The id of the Poll whose opening the Participant knows about, as text.
        announced_poll: nil,
        # "Poll closed", and with which Vote, for a while after it closes.
        poll_closed: nil,
        poll_closed_timer: nil
      )

    cond do
      not connected?(socket) -> {:ok, socket}
      place == :held -> {:ok, subscribe(socket)}
      true -> {:ok, preview_open_poll(socket)}
    end
  end

  # After a reconnect, the page would otherwise go back to the emoji until the
  # browser has sent its id, and take the Participant's focus with it. If the
  # database is busy, the Poll is read again once there is a Place.
  defp preview_open_poll(%{assigns: %{talk: talk}} = socket) do
    case DatabaseBusy.rescue_busy("open Poll not read", fn -> Polls.get_open_poll(talk.id) end) do
      {:error, :db_busy} -> socket
      poll -> show_poll(socket, poll)
    end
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
  # It also sends the Poll it was showing as `shown_poll`, so that a reconnect
  # doesn't announce the same Poll again.
  def handle_event("participant_key", params, socket) do
    socket =
      socket
      |> put_client_id(params)
      |> claim_place()
      |> assign(:unsaved_vote, params["unsaved_vote"])
      |> put_shown_poll(params["shown_poll"])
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
      option -> {:noreply, cast_vote(socket, option)}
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

  def handle_info({:open_poll_changed, poll}, socket), do: {:noreply, put_open_poll(socket, poll)}

  # The database was too busy to say which Poll is open or what the Participant
  # voted.
  def handle_info(:retry_open_poll, socket),
    do: {:noreply, socket |> load_open_poll() |> load_vote()}

  def handle_info(:hide_poll_closed, socket), do: {:noreply, hide_poll_closed(socket)}

  # Every slide report sends this, so often it's the Poll already on the page.
  defp put_open_poll(%{assigns: %{open_poll: %{id: id}}} = socket, %{id: id} = poll),
    do: assign(socket, :open_poll, poll)

  # A reopened Poll has this Participant's earlier Vote. Every page in the room
  # reads its own, but that is one small read, less than the Vote that follows.
  defp put_open_poll(socket, poll), do: socket |> show_poll(poll) |> load_vote()

  # Puts the Poll on the page without reading the Participant's Vote.
  defp show_poll(%{assigns: %{open_poll: nil}} = socket, nil), do: socket

  defp show_poll(%{assigns: %{open_poll: %{id: id}}} = socket, %{id: id} = poll),
    do: assign(socket, :open_poll, poll)

  defp show_poll(%{assigns: assigns} = socket, nil) do
    text =
      case find_option(assigns.open_poll, to_string(assigns.voted_option_id)) do
        nil -> "Poll closed"
        option -> "Poll closed. #{you_voted(option)}"
      end

    socket
    |> reset_poll(nil)
    |> assign(
      announcement: text,
      announced_poll: nil,
      poll_closed: text,
      poll_closed_timer: Process.send_after(self(), :hide_poll_closed, @poll_closed_ms)
    )
  end

  defp show_poll(socket, poll), do: socket |> hide_poll_closed() |> reset_poll(poll)

  defp reset_poll(socket, poll),
    do: assign(socket, open_poll: poll, voted_option_id: nil, vote_failed?: false)

  # The announcement goes too, or a screen reader would still find it on the page.
  defp hide_poll_closed(%{assigns: %{poll_closed: nil}} = socket), do: socket

  defp hide_poll_closed(socket) do
    Process.cancel_timer(socket.assigns.poll_closed_timer)
    assign(socket, poll_closed: nil, poll_closed_timer: nil, announcement: "")
  end

  # Waits for the Participant's Vote to be known, because it is part of the message.
  defp announce_opening(%{assigns: %{open_poll: poll} = assigns} = socket) do
    id = to_string(poll.id)

    if assigns.announced_poll == id do
      socket
    else
      assign(socket, announcement: opening_text(assigns), announced_poll: id)
    end
  end

  defp opening_text(%{open_poll: poll, voted_option_id: voted_option_id}) do
    last = poll.options |> Enum.map(& &1.position) |> Enum.max() |> Polls.letter()
    # A full stop makes a screen reader pause after a title that has none.
    stop = if poll.title =~ ~r/[[:punct:]]\s*$/u, do: "", else: "."
    text = "Poll open: #{poll.title}#{stop} Choose from A to #{last}."

    case find_option(poll, to_string(voted_option_id)) do
      nil -> text
      option -> "#{text} #{you_voted(option)}"
    end
  end

  defp you_voted(option), do: "You voted #{Polls.letter(option.position)}."

  defp load_vote(%{assigns: %{open_poll: nil}} = socket), do: socket

  defp load_vote(%{assigns: %{open_poll: poll}} = socket) do
    case Polls.fetch_voted_option_id(poll, participant_id(socket)) do
      {:ok, id} ->
        socket |> assign(:voted_option_id, id) |> announce_opening() |> check_unsaved_vote()

      {:error, :db_busy} ->
        retry_later(socket)
    end
  end

  defp check_unsaved_vote(%{assigns: %{unsaved_vote: nil}} = socket), do: socket

  defp check_unsaved_vote(%{assigns: assigns} = socket) do
    socket = assign(socket, :unsaved_vote, nil)

    case find_option(assigns.open_poll, assigns.unsaved_vote) do
      nil ->
        socket

      # The page had said that it wasn't saved.
      %{id: id} = option when id == assigns.voted_option_id ->
        assign(socket, vote_failed?: false, announcement: "Vote saved. #{you_voted(option)}")

      _not_saved ->
        assign(socket, :vote_failed?, true)
    end
  end

  defp load_open_poll(%{assigns: %{talk: talk}} = socket) do
    case DatabaseBusy.rescue_busy("open Poll not read", fn -> Polls.get_open_poll(talk.id) end) do
      {:error, :db_busy} -> retry_later(socket)
      poll -> show_poll(socket, poll)
    end
  end

  defp retry_later(socket) do
    Process.send_after(self(), :retry_open_poll, @retry_ms)
    socket
  end

  defp find_option(poll, id), do: Enum.find(poll.options, &(to_string(&1.id) == id))

  defp cast_vote(socket, option) do
    case Polls.cast_vote(socket.assigns.talk.id, option.id, participant_id(socket)) do
      {:ok, first_or_again} ->
        # Only now that the Vote is saved.
        if first_or_again == :first,
          do: Speechwave.ReactionBatcher.add_first_vote(socket.assigns.talk.slug)

        socket
        |> announce_vote(option)
        |> assign(voted_option_id: option.id, vote_failed?: false, unsaved_vote: nil)

      {:error, :not_open} ->
        socket

      # Without the announcement, so that the next one is heard even if it's the same.
      {:error, :db_busy} ->
        socket |> assign(vote_failed?: true, announcement: "") |> push_event("vote_failed", %{})
    end
  end

  # Tapping the chosen option again changes nothing, so there is nothing to say,
  # unless the page last said that a Vote wasn't saved.
  defp announce_vote(%{assigns: assigns} = socket, %{id: id} = option) do
    case assigns do
      %{voted_option_id: ^id, vote_failed?: false} ->
        socket

      %{voted_option_id: voted} when voted in [nil, id] ->
        assign(socket, :announcement, "Vote saved. #{you_voted(option)}")

      _another_option ->
        assign(socket, :announcement, "Vote changed. #{you_voted(option)}")
    end
  end

  # The same fallback as for a Place, so that every Vote has a key.
  defp participant_id(%{assigns: assigns}), do: assigns.client_id || assigns.connection_id

  # Only while that Poll is still open. If it closed, its next opening is news.
  defp put_shown_poll(%{assigns: %{open_poll: poll}} = socket, id) do
    shown? = poll != nil and to_string(poll.id) == id
    assign(socket, :announced_poll, if(shown?, do: id))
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

        assign(socket, place: :full, open_poll: nil)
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
    Polls.subscribe_to_open_poll(talk.id)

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
    do: "#{you_voted(voted)} You can change it while the poll is open."
end
