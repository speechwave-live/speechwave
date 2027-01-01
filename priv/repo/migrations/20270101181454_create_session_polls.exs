defmodule Speechwave.Repo.Migrations.CreateSessionPolls do
  use Ecto.Migration

  def change do
    create table(:session_polls) do
      add :talk_session_id, references(:talk_sessions, on_delete: :delete_all), null: false
      # No foreign key: a Session keeps its copy after the Poll is deleted
      # (ADR-0013). Ids are never reused, so this can't come to mean another Poll.
      add :poll_id, :integer, null: false
      add :title, :string, null: false
      add :slide_number, :integer, null: false
      add :opened_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:session_polls, [:talk_session_id, :poll_id])

    create table(:session_poll_options) do
      add :session_poll_id, references(:session_polls, on_delete: :delete_all), null: false
      # No foreign key, for the same reason.
      add :poll_option_id, :integer, null: false
      add :position, :integer, null: false
      add :text, :string

      timestamps(type: :utc_datetime)
    end

    create unique_index(:session_poll_options, [:session_poll_id, :poll_option_id])
  end
end
