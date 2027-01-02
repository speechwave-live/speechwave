defmodule Speechwave.Polls.Vote do
  @moduledoc """
  One Participant's chosen option in a Poll during a Session.

  It belongs to an option in the Session's copy of the Poll, not to a letter, so
  it stays with its answer if the options are reordered. `participant_key` is
  anonymous (see `Speechwave.ParticipantKey`).
  """
  use Ecto.Schema

  schema "votes" do
    field :participant_key, :string

    belongs_to :session_poll, Speechwave.Polls.SessionPoll
    belongs_to :session_poll_option, Speechwave.Polls.SessionPollOption

    timestamps(type: :utc_datetime)
  end
end
