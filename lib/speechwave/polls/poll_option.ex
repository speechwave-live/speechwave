defmodule Speechwave.Polls.PollOption do
  @moduledoc """
  One of the choices in a Poll.

  An option is identified by its id, never by its letter: the letter only
  follows from `position` (0 is A) and changes when options are reordered. Votes
  and each Session's copy of the Poll refer to the option (see ADR-0013).

  `text` is nil when the Speaker gave only the number of options.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "poll_options" do
    field :position, :integer
    field :text, :string

    belongs_to :poll, Speechwave.Polls.Poll

    timestamps(type: :utc_datetime)
  end

  @text_max 100

  @doc "`position` comes from the option's place in the list, not from the attrs."
  def changeset(option, attrs, position) do
    option
    |> cast(attrs, [:text])
    |> update_change(:text, &(&1 && String.trim(&1)))
    |> validate_length(:text, max: @text_max, count: :graphemes)
    |> put_change(:position, position)
  end
end
