defmodule Speechwave.Polls do
  @moduledoc """
  The Polls context: the Polls a Speaker sets up on a Talk, and which one is
  open during a Session.

  A Poll has a title, which ties it to a slide, and lettered options. Typing the
  text of the options is optional: either every option has text or none does.

  The functions for signed-in pages take the current `Scope` first and only
  reach Polls on Talks that belong to its User. Those for the Chrome extension's
  channel and the Participant page take a Talk's id.

  A Poll is open while there is an Active session and its Poll slide is showing.
  That is worked out from the two each time and not stored, so there is no
  separate state that could disagree with them.
  """
  import Ecto.Query

  alias Speechwave.Accounts.Scope
  alias Speechwave.CurrentSlides
  alias Speechwave.Plans
  alias Speechwave.Polls.Poll
  alias Speechwave.Polls.SessionPoll
  alias Speechwave.Polls.SessionPollOption
  alias Speechwave.Repo
  alias Speechwave.Talks
  alias Speechwave.Talks.Session
  alias Speechwave.Talks.Talk

  @doc "Lists a Talk's Polls with their options, oldest first."
  def list_polls(%Scope{user: user}, talk_id) do
    Repo.all(
      from p in Poll,
        join: t in Talk,
        on: t.id == p.talk_id,
        where: p.talk_id == ^talk_id and t.user_id == ^user.id,
        # Ids break ties between Polls created in the same second.
        order_by: [asc: p.inserted_at, asc: p.id],
        preload: [:options]
    )
  end

  @doc "Returns a Poll with its options, or nil if it's gone or isn't the User's."
  def get_poll(%Scope{user: user}, poll_id) do
    Repo.one(
      from p in Poll,
        join: t in Talk,
        on: t.id == p.talk_id,
        where: p.id == ^poll_id and t.user_id == ^user.id,
        preload: [:options]
    )
  end

  @doc """
  Creates a Poll on a Talk. Raises `Ecto.NoResultsError` if the Talk isn't the
  User's.

  `attrs` has a `"title"` and a list of `"options"`, each a map with a `"text"`
  that is blank when the Speaker gives only the number of options.

  Returns `{:error, :limit_reached}` if the Talk already has as many Polls as
  the User's Plan allows.
  """
  def create_poll(%Scope{} = scope, talk_id, attrs) do
    talk = Talks.get_talk!(scope, talk_id)

    write_transaction(fn ->
      count = Repo.aggregate(from(p in Poll, where: p.talk_id == ^talk.id), :count)

      with :ok <- Plans.check(:polls_per_talk, scope.user.plan, count) do
        %Poll{talk_id: talk.id}
        |> Poll.changeset(attrs)
        |> Repo.insert()
      end
    end)
    |> announce_change()
  end

  @doc """
  Changes a Poll, whatever the User's Plan. Returns `{:error, :not_found}` if
  the Poll is gone or isn't the User's.

  `attrs` are as in `create_poll/3`, and `"options"` is the complete new list.
  An option with the `"id"` of an existing one keeps that identity wherever it
  is in the list. One without is new, and existing options left out are deleted.
  """
  def update_poll(%Scope{} = scope, poll_id, attrs) do
    write_transaction(fn ->
      # Read again here, because the Poll may have changed since the form opened.
      case get_poll(scope, poll_id) do
        nil -> {:error, :not_found}
        poll -> poll |> Poll.changeset(attrs) |> Repo.update()
      end
    end)
    |> announce_change()
  end

  @doc """
  Deletes a Poll and its options. Does nothing if the Poll is already gone or
  isn't the User's.
  """
  def delete_poll(%Scope{} = scope, poll_id) do
    with %Poll{} = poll <- get_poll(scope, poll_id) do
      # Unlike `Repo.delete/1`, this doesn't raise if another page has just
      # deleted it.
      Repo.delete_all(from p in Poll, where: p.id == ^poll.id)
      announce_change({:ok, poll})
    end

    :ok
  end

  @doc """
  The id and title of each of a Talk's Polls, oldest first: what the Chrome
  extension needs to match slides.

  Takes no scope, because the channel has already checked who owns the Talk.
  """
  def list_poll_titles(talk_id) do
    Repo.all(
      from p in Poll,
        where: p.talk_id == ^talk_id,
        order_by: [asc: p.inserted_at, asc: p.id],
        select: %{id: p.id, title: p.title}
    )
  end

  @doc """
  Sends the calling process `:polls_changed` after every change to a Talk's
  Polls. The message carries no list, so that a receiver reads the latest one
  even if two changes arrive close together.
  """
  def subscribe_to_changes(talk_id),
    do: Phoenix.PubSub.subscribe(Speechwave.PubSub, changes_topic(talk_id))

  defp announce_change({:ok, %Poll{talk_id: talk_id}} = result) do
    Phoenix.PubSub.broadcast!(Speechwave.PubSub, changes_topic(talk_id), :polls_changed)
    result
  end

  defp announce_change(error), do: error

  defp changes_topic(talk_id), do: "polls:#{talk_id}"

  @doc """
  The open Poll of a Talk, as the Session's copy with its options, or nil.
  """
  def open_poll(talk_id) do
    case CurrentSlides.get(talk_id) do
      0 -> nil
      slide -> Repo.one(copy_on_slide(talk_id, slide))
    end
  end

  @doc """
  Like `open_poll/1`, but first makes the Session's copy if the slide showing is
  the first in the Session to match a Poll. Call it when the slide or the Active
  session has changed.
  """
  def open_shown_poll(talk_id) do
    case {open_poll(talk_id), CurrentSlides.get_with_poll(talk_id)} do
      {nil, {slide, poll_id}} when slide > 0 and is_integer(poll_id) ->
        first_opening(talk_id, slide, poll_id)

      {open, _shown} ->
        open
    end
  end

  # Once a Poll has its slide, the slide number decides, not the title match.
  defp copy_on_slide(talk_id, slide) do
    from c in SessionPoll,
      join: s in assoc(c, :talk_session),
      where: s.talk_id == ^talk_id and is_nil(s.ended_at) and c.slide_number == ^slide,
      order_by: [asc: c.id],
      limit: 1,
      preload: [:options]
  end

  # Returns nil if the Poll can't open here: there is no Active session, the
  # Poll isn't this Talk's, or another slide is already its Poll slide.
  defp first_opening(talk_id, slide, poll_id) do
    {:ok, copy} =
      write_transaction(fn ->
        # Another browser may have made the copy since it was last looked for.
        {:ok, Repo.one(copy_on_slide(talk_id, slide)) || insert_copy(talk_id, slide, poll_id)}
      end)

    copy
  end

  defp insert_copy(talk_id, slide, poll_id) do
    with %Session{} = session <- Talks.get_active_session(talk_id),
         %Poll{} = poll <- Repo.get_by(Poll, id: poll_id, talk_id: talk_id),
         nil <- Repo.get_by(SessionPoll, talk_session_id: session.id, poll_id: poll.id) do
      poll = Repo.preload(poll, :options)

      Repo.insert!(%SessionPoll{
        talk_session_id: session.id,
        poll_id: poll.id,
        title: poll.title,
        slide_number: slide,
        opened_at: DateTime.utc_now(:second),
        options:
          for option <- poll.options do
            %SessionPollOption{
              poll_option_id: option.id,
              position: option.position,
              text: option.text
            }
          end
      })
    else
      _ -> nil
    end
  end

  # For writes that depend on what was just read. By default SQLite only takes
  # the write lock at the first write, so two saves could both read first and
  # both pass a check. `:immediate` takes the lock before reading.
  defp write_transaction(fun), do: Repo.transact(fun, mode: :immediate)

  @doc "Returns a changeset for a Poll form."
  def change_poll(%Poll{} = poll, attrs \\ %{}), do: Poll.changeset(poll, attrs)

  @doc "The fewest options a Poll can have."
  defdelegate min_options, to: Poll

  @doc "The most options a Poll can have."
  defdelegate max_options, to: Poll

  @doc "The letter shown for an option: 0 is A, 1 is B and so on."
  def letter(position) when position in 0..25, do: <<?A + position>>
end
