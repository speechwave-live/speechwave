defmodule Speechwave.Polls do
  @moduledoc """
  The Polls context: the Polls a Speaker sets up on a Talk.

  A Poll has a title, which ties it to a slide, and lettered options. Typing the
  text of the options is optional: either every option has text or none does.

  Functions take the current `Scope` first and only reach Polls on Talks that
  belong to its User.
  """
  import Ecto.Query

  alias Speechwave.Accounts.Scope
  alias Speechwave.Plans
  alias Speechwave.Polls.Poll
  alias Speechwave.Repo
  alias Speechwave.Talks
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
  end

  @doc """
  Deletes a Poll and its options. Does nothing if the Poll is already gone or
  isn't the User's.
  """
  def delete_poll(%Scope{user: user}, poll_id) do
    own_talks = from t in Talk, where: t.user_id == ^user.id, select: t.id

    Repo.delete_all(from p in Poll, where: p.id == ^poll_id and p.talk_id in subquery(own_talks))

    :ok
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
