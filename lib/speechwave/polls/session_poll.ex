defmodule Speechwave.Polls.SessionPoll do
  @moduledoc """
  A Session's own copy of a Poll, made when the Poll first opens in it.

  Participants see the copy, and Votes belong to its options, so that past
  results keep the wording the Audience saw (see ADR-0013). `poll_id` is the
  identity of the original, which may have been deleted since.

  `slide_number` is the Poll slide in this Session, which can change until the
  Poll has a Vote, and `opened_at` is when the Poll first opened on that slide.
  """
  use Ecto.Schema

  alias Speechwave.Polls.SessionPollOption

  schema "session_polls" do
    field :poll_id, :integer
    field :title, :string
    field :slide_number, :integer
    field :opened_at, :utc_datetime

    belongs_to :talk_session, Speechwave.Talks.Session
    has_many :options, SessionPollOption, preload_order: [asc: :position]

    timestamps(type: :utc_datetime)
  end
end
