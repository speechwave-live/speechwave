defmodule SpeechwaveWeb.PollsLive do
  @moduledoc """
  The Polls page of one Talk, where its Speaker sets up Polls.

  While the form is open, `draft` holds what the Speaker has entered so far. It
  can hold things a Poll can't, such as answers that are typed but hidden
  because "Provide the answers too" was unticked again. `form` is always built
  from it. `draft.poll` is the Poll being edited, or an empty one for a new Poll.

  Each answer in the draft has a key that stays with it when it moves. The
  browser can send the form before it hears about a move or a removal, and
  matching by place would then put the old order back. An answer's `id` is that
  of its saved option, or nil if it has none yet. `taken_off` holds the answers
  removed with the − button, latest first, for + to bring back.

  `new_poll_id` is the Poll added last, which shows a checklist for its two
  slides until the page is left.
  """
  use SpeechwaveWeb, :live_view

  alias Speechwave.Plans
  alias Speechwave.Polls
  alias Speechwave.Polls.Poll
  alias Speechwave.Polls.PollOption
  alias Speechwave.Polls.ResultsDrawing
  alias Speechwave.Talks
  alias SpeechwaveWeb.ExtensionConnections

  @starting_options 4
  # For pictures of results, by the option's position: one for each option a
  # Poll can have
  @made_up_votes [9, 24, 5, 3, 2, 2, 1, 1]
  # Shown in the pictures on an empty page
  @example_poll %Poll{
    title: "Which database do you reach for first?",
    options: [
      %PollOption{id: 1, position: 0, text: "PostgreSQL"},
      %PollOption{id: 2, position: 1, text: "SQLite"},
      %PollOption{id: 3, position: 2, text: "Something else"}
    ]
  }
  @form_events ~w(change save cancel fewer_options more_options move_answer remove_answer)

  def mount(%{"talk_id" => talk_id}, _session, socket) do
    scope = socket.assigns.current_scope
    talk = Talks.get_talk!(scope, talk_id)

    # Subscribes before reading, so a change in between isn't missed.
    if connected?(socket), do: ExtensionConnections.subscribe(scope.user)

    {:ok,
     socket
     |> assign(
       talk: talk,
       page_title: "Polls · Speechwave",
       min_options: Polls.min_options(),
       max_options: Polls.max_options(),
       poll_limit: Plans.limit(:polls_per_talk, scope.user.plan),
       example_poll: @example_poll,
       new_poll_id: nil
     )
     |> assign_old_extension()
     |> close_form()
     |> load_polls()}
  end

  # One of the Speaker's Chrome extensions has connected or disconnected.
  def handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff"}, socket),
    do: {:noreply, assign_old_extension(socket)}

  # The form has closed since the event was sent, for example after a double
  # click on "Save poll".
  def handle_event(event, _params, %{assigns: %{draft: nil}} = socket)
      when event in @form_events,
      do: {:noreply, socket}

  def handle_event("new", _params, socket) do
    {:noreply,
     put_draft(socket, new_draft(%Poll{}, List.duplicate(%PollOption{}, @starting_options)))}
  end

  def handle_event("edit", %{"id" => id}, socket) do
    case Polls.get_poll(socket.assigns.current_scope, id) do
      nil -> {:noreply, poll_gone(socket, "That poll has been deleted.")}
      poll -> {:noreply, put_draft(socket, new_draft(poll, poll.options))}
    end
  end

  # Sent from another Poll's form, just before this one replaced it.
  def handle_event(event, %{"poll" => %{"id" => id}}, %{assigns: %{draft: draft}} = socket)
      when event in ~w(change save) and id != draft.poll_id_param,
      do: {:noreply, socket}

  def handle_event("cancel", _params, socket), do: {:noreply, close_form(socket)}

  def handle_event("change", %{"poll" => params}, socket) do
    {:noreply, put_draft(socket, merge_params(socket.assigns.draft, params))}
  end

  def handle_event("fewer_options", _params, socket) do
    %{answers: answers, taken_off: taken_off} = draft = socket.assigns.draft

    if length(answers) > Polls.min_options() do
      {answers, [last]} = Enum.split(answers, -1)
      {:noreply, put_draft(socket, %{draft | answers: answers, taken_off: [last | taken_off]})}
    else
      {:noreply, socket}
    end
  end

  def handle_event("more_options", _params, socket) do
    %{answers: answers, next_key: key} = draft = socket.assigns.draft

    cond do
      length(answers) >= Polls.max_options() ->
        {:noreply, socket}

      # Undo a click on −, so that a saved option stays the same one.
      draft.taken_off != [] ->
        [last | rest] = draft.taken_off
        {:noreply, put_draft(socket, %{draft | answers: answers ++ [last], taken_off: rest})}

      true ->
        answers = answers ++ [%{key: key, id: nil, text: ""}]
        {:noreply, put_draft(socket, %{draft | answers: answers, next_key: key + 1})}
    end
  end

  def handle_event("remove_answer", %{"key" => key}, socket) do
    {:noreply, remove_answer(socket, String.to_integer(key))}
  end

  def handle_event("move_answer", %{"key" => key, "by" => by}, socket) do
    draft = socket.assigns.draft
    from = Enum.find_index(draft.answers, &(&1.key == String.to_integer(key)))
    to = from && from + String.to_integer(by)

    if to in 0..(length(draft.answers) - 1),
      do: {:noreply, put_draft(socket, %{draft | answers: Enum.slide(draft.answers, from, to)})},
      else: {:noreply, socket}
  end

  def handle_event("save", %{"poll" => params}, socket) do
    draft = merge_params(socket.assigns.draft, params)

    case save_poll(socket, draft) do
      {:ok, poll} ->
        new_poll_id = if draft.poll.id, do: socket.assigns.new_poll_id, else: poll.id

        # Set before the list is read again, because a listed Poll is only drawn
        # again when it is put back in the stream.
        {:noreply, socket |> assign(new_poll_id: new_poll_id) |> close_form() |> load_polls()}

      # Another page added the last Poll allowed. The limit message takes the
      # form's place, and the draft is kept for when there is room again.
      {:error, :limit_reached} ->
        {:noreply, socket |> put_draft(draft) |> load_polls()}

      {:error, :not_found} ->
        message = "That poll has been deleted, so your changes weren't saved."
        {:noreply, poll_gone(socket, message)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, draft: draft, form: poll_form(changeset))}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    :ok = Polls.delete_poll(socket.assigns.current_scope, id)
    draft = socket.assigns.draft
    editing_it? = draft && to_string(draft.poll.id) == to_string(id)

    {:noreply, load_polls(if(editing_it?, do: close_form(socket), else: socket))}
  end

  def handle_event("clipboard_copy", %{"message" => message}, socket) do
    {:noreply, put_flash(socket, :info, message)}
  end

  defp assign_old_extension(socket) do
    %{current_scope: scope, talk: talk} = socket.assigns
    assign(socket, old_extension?: ExtensionConnections.too_old_for_polls?(scope.user, talk))
  end

  defp save_poll(socket, %{poll: %Poll{id: nil}} = draft),
    do: Polls.create_poll(socket.assigns.current_scope, socket.assigns.talk.id, attrs(draft))

  defp save_poll(socket, draft),
    do: Polls.update_poll(socket.assigns.current_scope, draft.poll.id, attrs(draft))

  defp poll_gone(socket, message),
    do: socket |> close_form() |> load_polls() |> put_flash(:error, message)

  # Reads the whole list again, so the count is right even if another page has
  # changed it.
  defp load_polls(socket) do
    %{current_scope: scope, talk: talk} = socket.assigns
    polls = Polls.list_polls(scope, talk.id)
    count = length(polls)

    socket
    |> assign(
      poll_count: count,
      limit_reached?: Plans.check(:polls_per_talk, scope.user.plan, count) != :ok
    )
    |> stream(:polls, polls, reset: true)
  end

  defp heading(count, limit) when is_integer(limit) and count <= limit,
    do: "#{count} of #{limit} Polls"

  defp heading(1, _limit), do: "1 Poll"
  defp heading(count, _limit), do: "#{count} Polls"

  defp limit_message(count, limit) when count > limit do
    "This talk has #{count} Polls, more than the #{limit} the Free plan allows. " <>
      "Delete #{count - limit + 1} to add another."
  end

  defp limit_message(count, _limit) do
    "This talk has #{count} Polls, the most the Free plan allows. Delete one to add another."
  end

  defp new_draft(%Poll{} = poll, options) do
    answers =
      for {option, key} <- Enum.with_index(options),
          do: %{key: key, id: option.id, text: option.text || ""}

    %{
      poll: poll,
      # The Poll's id as the form sends it back: "" for a new Poll.
      poll_id_param: to_string(poll.id),
      title: poll.title || "",
      provide_answers?: Polls.typed_answers?(options),
      answers: answers,
      taken_off: [],
      next_key: length(answers)
    }
  end

  defp close_form(socket), do: assign(socket, draft: nil, form: nil)

  defp put_draft(socket, draft) do
    assign(socket, draft: draft, form: poll_form(Polls.change_poll(draft.poll, attrs(draft))))
  end

  # Each Poll's form has its own field ids, so going from one Poll's form
  # straight to another's gives a new title field, which takes the focus.
  defp poll_form(%{data: %Poll{id: nil}} = changeset), do: to_form(changeset)
  defp poll_form(%{data: poll} = changeset), do: to_form(changeset, id: "poll-#{poll.id}")

  defp remove_answer(socket, key) do
    draft = socket.assigns.draft

    if length(draft.answers) > Polls.min_options(),
      do: put_draft(socket, %{draft | answers: Enum.reject(draft.answers, &(&1.key == key))}),
      else: socket
  end

  # The answer boxes are only in the params while they are shown.
  defp merge_params(draft, params) do
    typed = params["answers"] || %{}

    %{
      draft
      | title: params["title"] || draft.title,
        provide_answers?: params["provide_answers"] == "true",
        answers: Enum.map(draft.answers, &%{&1 | text: typed[to_string(&1.key)] || &1.text})
    }
  end

  defp attrs(draft) do
    options =
      for answer <- draft.answers,
          do: %{
            "id" => answer.id,
            "text" => if(draft.provide_answers?, do: answer.text, else: "")
          }

    %{"title" => draft.title, "options" => options}
  end

  attr :poll, Poll, required: true
  attr :id, :string, required: true

  # A blank slide with the Poll's results as the Chrome extension would show
  # them, if the Votes were the made-up ones.
  defp example_results_slide(assigns) do
    votes = assigns.poll.options |> Enum.map(& &1.id) |> Enum.zip(@made_up_votes) |> Map.new()
    assigns = assign(assigns, :drawing, ResultsDrawing.draw(assigns.poll, votes))

    ~H"""
    <div id={@id} class="relative aspect-video rounded border border-gray-300 bg-white shadow">
      <img
        src={@drawing.image}
        alt={"Example with made-up votes. #{@drawing.description}"}
        class="absolute"
        style={"left: #{@drawing.left}%; top: #{@drawing.top}%; width: #{@drawing.width}%; height: #{@drawing.height}%"}
      />
    </div>
    """
  end

  attr :poll, Poll, required: true
  attr :id, :string, required: true
  attr :class, :string, default: "text-indigo-600 hover:text-indigo-800"

  defp copy_title_button(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      phx-hook="CopyToClipboard"
      data-clipboard-text={@poll.title}
      data-flash-message="Poll title copied to clipboard"
      class={["inline-flex items-center gap-1 text-xs font-medium", @class]}
    >
      <.icon name="hero-clipboard-document" class="copy-icon-idle h-4 w-4" />
      <.icon name="hero-clipboard-document-check" class="copy-icon-copied hidden h-4 w-4" />
      Copy title
    </button>
    """
  end

  defp last_letter(options), do: Polls.letter(length(options) - 1)

  # Styles passed to <.input>, which then adds none of its own.
  defp field_class do
    "w-full rounded-lg border border-gray-300 bg-white px-3 py-2 text-sm text-gray-900"
  end

  defp field_error_class, do: "border-red-500"

  defp step_button_class do
    "h-8 w-8 rounded-lg border border-gray-300 bg-white text-gray-900 disabled:opacity-40"
  end
end
