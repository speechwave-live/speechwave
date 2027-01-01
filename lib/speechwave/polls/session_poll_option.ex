defmodule Speechwave.Polls.SessionPollOption do
  @moduledoc """
  One option in a Session's copy of a Poll. `poll_option_id` is the identity of
  the original option, which stays the same in every Session's copy.
  """
  use Ecto.Schema

  schema "session_poll_options" do
    field :poll_option_id, :integer
    field :position, :integer
    field :text, :string

    belongs_to :session_poll, Speechwave.Polls.SessionPoll

    timestamps(type: :utc_datetime)
  end
end
