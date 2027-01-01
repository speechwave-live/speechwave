defmodule Speechwave.Repo.Migrations.CreatePolls do
  use Ecto.Migration

  def change do
    create table(:polls) do
      add :talk_id, references(:talks, on_delete: :delete_all), null: false
      add :title, :string, null: false
      # The title reduced to what the title matching rule compares.
      add :title_key, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:polls, [:talk_id, :title_key])

    create table(:poll_options) do
      add :poll_id, references(:polls, on_delete: :delete_all), null: false
      add :position, :integer, null: false
      add :text, :string

      timestamps(type: :utc_datetime)
    end

    create index(:poll_options, [:poll_id])
  end
end
