defmodule Speechwave.Polls.Poll do
  use Ecto.Schema
  import Ecto.Changeset

  alias Speechwave.Polls.PollOption
  alias Speechwave.Polls.TitleMatch

  schema "polls" do
    field :title, :string
    # Derived from the title. The unique index on it stops two Polls in one
    # Talk sharing a title.
    field :title_key, :string

    belongs_to :talk, Speechwave.Talks.Talk
    has_many :options, PollOption, preload_order: [asc: :position], on_replace: :delete

    timestamps(type: :utc_datetime)
  end

  @title_max 200
  @min_options 2
  @max_options 8

  def min_options, do: @min_options
  def max_options, do: @max_options

  def changeset(poll, attrs) do
    poll
    |> cast(attrs, [:title])
    |> update_change(:title, &(&1 && String.trim(&1)))
    |> validate_required([:title])
    |> validate_length(:title, max: @title_max, count: :graphemes)
    |> put_title_key()
    |> unique_constraint([:talk_id, :title_key],
      error_key: :title,
      message:
        "Another poll in this talk has the same title. Capitals, spaces and closing punctuation don't make a title different."
    )
    |> cast_assoc(:options, with: &PollOption.changeset/3, required: true)
    |> validate_length(:options,
      min: @min_options,
      max: @max_options,
      message: "A poll needs #{@min_options} to #{@max_options} options."
    )
    |> validate_all_or_no_answers()
  end

  defp put_title_key(changeset) do
    title = get_change(changeset, :title)
    key = title && TitleMatch.key(title)

    case key do
      nil -> changeset
      # Every untitled slide would match it.
      "" -> add_error(changeset, :title, "needs more than punctuation")
      key -> put_change(changeset, :title_key, key)
    end
  end

  # Participants should never see a Poll where only some options have text.
  defp validate_all_or_no_answers(changeset) do
    texts = changeset |> get_field(:options) |> Enum.map(& &1.text)
    blank = Enum.count(texts, &is_nil/1)

    if blank in [0, length(texts)] do
      changeset
    else
      add_error(
        changeset,
        :options,
        "%{blank} of %{total} answers are blank. Fill in every answer, or clear them all to use letters only.",
        blank: blank,
        total: length(texts)
      )
    end
  end
end
