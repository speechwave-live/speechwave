defmodule Speechwave.Polls do
  @moduledoc """
  The Polls context: the Polls a Speaker sets up on a Talk, and which one is
  open during a Session.

  A Poll has a title, which ties it to a slide, and lettered options. Typing the
  text of the options is optional: either every option has text or none does.

  The functions for signed-in pages take the current `Scope` first and only
  reach Polls on Talks that belong to its User. Those for the Chrome extension's
  channel and the Participant page take a Talk's id.

  A Poll is open while there is an Active session and its Poll slide is showing,
  which is the slide last reported (see `Speechwave.CurrentSlides`).
  That is worked out from the two each time and not stored, so there is no
  separate state that could disagree with them.
  """
  import Ecto.Query

  alias Speechwave.Accounts.Scope
  alias Speechwave.CurrentSlides
  alias Speechwave.DatabaseBusy
  alias Speechwave.ParticipantKey
  alias Speechwave.Plans
  alias Speechwave.Polls.Poll
  alias Speechwave.Polls.SessionPoll
  alias Speechwave.Polls.SessionPollOption
  alias Speechwave.Polls.Vote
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

  @doc "True if the Speaker typed the answers. Either every option has text or none does."
  def typed_answers?(options), do: Enum.any?(options, & &1.text)

  @doc """
  The open Poll of a Talk, as the Session's copy with its options, or nil.
  """
  def get_open_poll(talk_id), do: get_copy_on_slide(talk_id, showing_slide(talk_id))

  @doc """
  Like `get_open_poll/1`, but first makes the slide showing a Poll slide if its
  title matches a Poll that has none yet in the Session, or whose Poll slide can
  still change.

  If the database is too busy to answer, it returns nil, so that Participants
  get the emoji back. The next slide report tries again.
  """
  def ensure_open_poll(talk_id) do
    {slide, poll_id} = CurrentSlides.get_report(talk_id)

    result =
      DatabaseBusy.rescue_busy("open Poll not worked out", fn ->
        get_copy_on_slide(talk_id, slide) || open_by_title(talk_id, slide, poll_id)
      end)

    if result == {:error, :db_busy}, do: nil, else: result
  end

  @doc """
  Works out which Poll of a Talk is open, as in `ensure_open_poll/1`, and tells
  the processes that called `subscribe_to_open_poll/1`. Call it whenever the
  slide or the Active session has changed.
  """
  def update_open_poll(talk_id) do
    poll = ensure_open_poll(talk_id)
    message = {:open_poll_changed, poll}
    Phoenix.PubSub.broadcast!(Speechwave.PubSub, open_poll_topic(talk_id), message)

    # Another browser may have reported a slide, or the Session ended, while this
    # was being worked out. Its message may have gone out first, which would leave
    # phones with this older one. So whoever sends last checks that it still holds.
    if outdated?(talk_id, poll), do: update_open_poll(talk_id), else: :ok
  end

  defp outdated?(talk_id, sent) do
    case DatabaseBusy.rescue_busy("open Poll not checked", fn -> get_open_poll(talk_id) end) do
      {:error, :db_busy} -> false
      current -> (current && current.id) != (sent && sent.id)
    end
  end

  @doc """
  Sends the calling process `{:open_poll_changed, poll}` after anything that may
  open or close a Poll of the Talk, with nil if none is open. The message carries
  the Poll, so that a full room doesn't read it from the database at the same
  moment.
  """
  def subscribe_to_open_poll(talk_id),
    do: Phoenix.PubSub.subscribe(Speechwave.PubSub, open_poll_topic(talk_id))

  defp open_poll_topic(talk_id), do: "open_poll:#{talk_id}"

  defp showing_slide(talk_id), do: talk_id |> CurrentSlides.get_report() |> elem(0)

  # Once a Poll has its slide, the slide number decides, not the title match.
  # Slide 0 means that no slide is showing, and there is none before it.
  defp get_copy_on_slide(_talk_id, slide) when slide <= 0, do: nil

  defp get_copy_on_slide(talk_id, slide) do
    Repo.one(
      from c in SessionPoll,
        join: s in assoc(c, :talk_session),
        where: s.talk_id == ^talk_id and is_nil(s.ended_at) and c.slide_number == ^slide,
        order_by: [asc: c.id],
        limit: 1,
        preload: [:options]
    )
  end

  defp open_by_title(_talk_id, slide, poll_id) when slide == 0 or is_nil(poll_id), do: nil

  defp open_by_title(talk_id, slide, poll_id) do
    # Most matching slides have nothing to save, such as those shown without a
    # Session. Checking first keeps them from taking the write lock.
    if poll_slide_change(talk_id, slide, poll_id) do
      {:ok, copy} =
        write_transaction(fn ->
          # Checked again, because another browser may have opened the Poll or a
          # Participant may have voted since.
          copy =
            get_copy_on_slide(talk_id, slide) ||
              talk_id |> poll_slide_change(slide, poll_id) |> save_copy(slide)

          {:ok, copy}
        end)

      copy
    end
  end

  # What it takes to make this slide the Poll slide: a new copy for the Active
  # session, or moving the copy it has. Returns nil if there is no Active
  # session, the Poll isn't this Talk's, or another slide stays the Poll slide.
  defp poll_slide_change(talk_id, slide, poll_id) do
    with %Session{} = session <- Talks.get_active_session(talk_id),
         %Poll{} = poll <- Repo.get_by(Poll, id: poll_id, talk_id: talk_id) do
      copy = Repo.get_by(SessionPoll, talk_session_id: session.id, poll_id: poll.id)

      cond do
        is_nil(copy) -> {:insert, session, poll}
        can_move?(copy, slide) -> {:move, copy}
        true -> nil
      end
    else
      _ -> nil
    end
  end

  # The first match may be an agenda slide with the same title, so until there is
  # a Vote a later match takes over. The slide directly after the Poll slide is
  # always its Results slide, and may well repeat the title.
  defp can_move?(copy, slide),
    do: slide != copy.slide_number + 1 and not has_votes?(copy)

  defp has_votes?(copy), do: Repo.exists?(from v in Vote, where: v.session_poll_id == ^copy.id)

  defp save_copy(nil, _slide), do: nil

  # The earlier slide, such as an agenda, turned out not to be the Poll slide, so
  # the time the Poll first opened starts again too.
  defp save_copy({:move, copy}, slide) do
    copy
    |> Ecto.Changeset.change(slide_number: slide, opened_at: DateTime.utc_now(:second))
    |> Repo.update!()
    |> Repo.preload(:options)
  end

  defp save_copy({:insert, session, poll}, slide) do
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
  end

  @doc """
  Saves a Participant's Vote for an option of a Talk's open Poll, or changes the
  one they have. `option_id` is an option in the Session's copy, and `client_id`
  identifies the Participant, as in `Speechwave.ParticipantKey.derive/2`.

  Returns `{:ok, :first}` for the Participant's first Vote in this Poll during the
  Session, and `{:ok, :again}` if they already had one.

  Returns `{:error, :not_open}` if the option isn't in the Poll that is open, and
  `{:error, :db_busy}` if the database was too busy to save the Vote.

  Once a Vote is saved, it tells the processes that called `subscribe_to_votes/1`.
  """
  def cast_vote(talk_id, option_id, client_id) do
    result =
      DatabaseBusy.rescue_busy("Vote not saved", fn ->
        # The Poll is read under the write lock, so the Session can't end or the
        # options change between the check and the write.
        write_transaction(fn ->
          talk_id |> get_open_poll() |> save_vote(option_id, client_id)
        end)
      end)

    with {:ok, _first_or_again} <- result do
      Phoenix.PubSub.broadcast!(Speechwave.PubSub, votes_topic(talk_id), :votes_changed)
      result
    end
  end

  @doc """
  Sends the calling process `:votes_changed` after every Vote for a Poll of the
  Talk. That can be after the Poll has closed, if the Vote was being saved at the
  time. In a full room there are many, so a receiver should wait for more before
  it reads the results.
  """
  def subscribe_to_votes(talk_id),
    do: Phoenix.PubSub.subscribe(Speechwave.PubSub, votes_topic(talk_id))

  defp votes_topic(talk_id), do: "votes:#{talk_id}"

  defp save_vote(nil, _option_id, _client_id), do: {:error, :not_open}

  defp save_vote(copy, option_id, client_id) do
    if Enum.any?(copy.options, &(&1.id == option_id)) do
      key = ParticipantKey.derive(copy.talk_session_id, client_id)

      case get_vote(copy, key) do
        nil ->
          Repo.insert!(%Vote{
            session_poll_id: copy.id,
            participant_key: key,
            session_poll_option_id: option_id
          })

          {:ok, :first}

        # Choosing the same option again changes nothing, so nothing is written.
        vote ->
          vote |> Ecto.Changeset.change(session_poll_option_id: option_id) |> Repo.update!()
          {:ok, :again}
      end
    else
      {:error, :not_open}
    end
  end

  @doc """
  The id of the option a Participant has voted for in a Session's copy of a Poll,
  as `{:ok, id}`, or `{:ok, nil}` without a Vote. `client_id` is as in
  `cast_vote/3`.

  Returns `{:error, :db_busy}` if the database was too busy to answer, which says
  nothing about whether there is a Vote.
  """
  def fetch_voted_option_id(%SessionPoll{} = copy, client_id) do
    key = ParticipantKey.derive(copy.talk_session_id, client_id)

    DatabaseBusy.rescue_busy("Vote not read", fn ->
      vote = get_vote(copy, key)
      {:ok, vote && vote.session_poll_option_id}
    end)
  end

  defp get_vote(copy, key),
    do: Repo.get_by(Vote, session_poll_id: copy.id, participant_key: key)

  @doc """
  Decides what a browser should show over `slide` of a Talk, which is a Results
  slide if the one before it is the Poll slide of a Poll in the Active session.

  `poll_id` is the Poll whose title the browser matched on the slide, or nil.
  `drawn` is the Session's copy of the Poll whose results the browser has there,
  nil if it has none, or `:unknown`.

  Returns one of:

    * `{:draw, poll, votes}`, with the Session's copy of the Poll and a map of its
      options' ids to their number of Votes.
    * `:remove`, if the slide belongs to another Poll or the results are gone from
      the Active session.
    * `:keep`, to leave the slide as it is. Results outlast their Session: once it
      has ended, they stay until the Speaker leaves the slide.

  Takes no scope, because the channel has already checked who owns the Talk.
  """
  def results_to_show(talk_id, slide, poll_id, drawn) do
    results = get_results(talk_id, slide - 1)

    cond do
      # Without results from the slide before, there can't be any to remove.
      poll_slide?(talk_id, slide, poll_id) ->
        if drawn == :unknown and is_nil(results), do: :keep, else: :remove

      results ->
        results

      in_active_session?(talk_id, drawn) ->
        :remove

      true ->
        :keep
    end
  end

  defp get_results(talk_id, poll_slide) do
    with %SessionPoll{} = copy <- get_copy_on_slide(talk_id, poll_slide),
         votes when votes != %{} <- count_votes(copy) do
      {:draw, copy, votes}
    else
      _ -> nil
    end
  end

  # A Poll that matches may not have opened yet, for instance because another
  # browser has reported a slide since. The slide shows its question all the same.
  defp poll_slide?(talk_id, slide, poll_id) do
    get_copy_on_slide(talk_id, slide) != nil or
      (poll_id != nil and poll_slide_change(talk_id, slide, poll_id) != nil)
  end

  defp in_active_session?(talk_id, %SessionPoll{talk_session_id: session_id}),
    do: match?(%Session{id: ^session_id}, Talks.get_active_session(talk_id))

  defp in_active_session?(_talk_id, _none_or_unknown), do: false

  defp count_votes(copy) do
    Repo.all(
      from v in Vote,
        where: v.session_poll_id == ^copy.id,
        group_by: v.session_poll_option_id,
        select: {v.session_poll_option_id, count(v.id)}
    )
    |> Map.new()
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
