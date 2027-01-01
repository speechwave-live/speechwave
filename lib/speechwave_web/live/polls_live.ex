defmodule SpeechwaveWeb.PollsLive do
  @moduledoc """
  The Polls page of one Talk, where its Speaker sets up Polls.

  While the form is open, `draft` holds what the Speaker has entered so far. It
  can hold things a Poll can't, such as answers that are typed but hidden
  because "Provide the answers too" was unticked again. `form` is always built
  from it.
  """
  use SpeechwaveWeb, :live_view

  alias Speechwave.Polls
  alias Speechwave.Polls.Poll
  alias Speechwave.Talks

  @starting_options 4
  @form_events ~w(change save cancel fewer_options more_options move_answer remove_answer)

  def mount(%{"talk_id" => talk_id}, _session, socket) do
    scope = socket.assigns.current_scope
    talk = Talks.get_talk!(scope, talk_id)

    {:ok,
     socket
     |> assign(
       talk: talk,
       page_title: "Polls · Speechwave",
       min_options: Polls.min_options(),
       max_options: Polls.max_options()
     )
     |> close_form()
     |> stream(:polls, Polls.list_polls(scope, talk.id))}
  end

  # The form has closed since the event was sent, for example after a double
  # click on "Save poll".
  def handle_event(event, _params, %{assigns: %{draft: nil}} = socket)
      when event in @form_events,
      do: {:noreply, socket}

  def handle_event("new", _params, socket) do
    draft = %{
      title: "",
      provide_answers?: false,
      answers: List.duplicate("", @starting_options)
    }

    {:noreply, put_draft(socket, draft)}
  end

  def handle_event("cancel", _params, socket), do: {:noreply, close_form(socket)}

  def handle_event("change", %{"poll" => params}, socket) do
    {:noreply, put_draft(socket, merge_params(socket.assigns.draft, params))}
  end

  def handle_event("fewer_options", _params, socket) do
    {:noreply, remove_answer(socket, length(socket.assigns.draft.answers) - 1)}
  end

  def handle_event("more_options", _params, socket) do
    answers = socket.assigns.draft.answers

    if length(answers) < Polls.max_options(),
      do: {:noreply, put_answers(socket, answers ++ [""])},
      else: {:noreply, socket}
  end

  def handle_event("remove_answer", %{"index" => index}, socket) do
    {:noreply, remove_answer(socket, String.to_integer(index))}
  end

  def handle_event("move_answer", %{"index" => index, "by" => by}, socket) do
    answers = socket.assigns.draft.answers
    from = String.to_integer(index)
    to = from + String.to_integer(by)
    places = 0..(length(answers) - 1)

    if from in places and to in places,
      do: {:noreply, put_answers(socket, Enum.slide(answers, from, to))},
      else: {:noreply, socket}
  end

  def handle_event("save", %{"poll" => params}, socket) do
    %{current_scope: scope, talk: talk} = socket.assigns
    draft = merge_params(socket.assigns.draft, params)

    case Polls.create_poll(scope, talk.id, attrs(draft)) do
      {:ok, poll} ->
        {:noreply, socket |> close_form() |> stream_insert(:polls, poll)}

      {:error, changeset} ->
        {:noreply, assign(socket, draft: draft, form: to_form(changeset))}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    :ok = Polls.delete_poll(socket.assigns.current_scope, id)
    {:noreply, stream_delete_by_dom_id(socket, :polls, "polls-#{id}")}
  end

  def handle_event("clipboard_copy", %{"message" => message}, socket) do
    {:noreply, put_flash(socket, :info, message)}
  end

  defp close_form(socket), do: assign(socket, draft: nil, form: nil)

  defp put_draft(socket, draft) do
    assign(socket, draft: draft, form: to_form(Polls.change_poll(%Poll{}, attrs(draft))))
  end

  defp put_answers(socket, answers),
    do: put_draft(socket, %{socket.assigns.draft | answers: answers})

  defp remove_answer(socket, index) do
    answers = socket.assigns.draft.answers

    if length(answers) > Polls.min_options(),
      do: put_answers(socket, List.delete_at(answers, index)),
      else: socket
  end

  # The answer boxes are only in the params while they are shown.
  defp merge_params(draft, params) do
    typed = params["options"] || %{}

    answers =
      for {answer, index} <- Enum.with_index(draft.answers) do
        get_in(typed, [to_string(index), "text"]) || answer
      end

    %{
      title: params["title"] || draft.title,
      provide_answers?: params["provide_answers"] == "true",
      answers: answers
    }
  end

  defp attrs(draft) do
    options =
      for answer <- draft.answers,
          do: %{"text" => if(draft.provide_answers?, do: answer, else: "")}

    %{"title" => draft.title, "options" => options}
  end

  defp typed_answers?(%Poll{options: options}), do: Enum.any?(options, & &1.text)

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
