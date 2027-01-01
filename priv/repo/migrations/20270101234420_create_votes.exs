defmodule Speechwave.Repo.Migrations.CreateVotes do
  use Ecto.Migration

  def change do
    create table(:votes) do
      add :session_poll_id, references(:session_polls, on_delete: :delete_all), null: false

      add :session_poll_option_id, references(:session_poll_options, on_delete: :delete_all),
        null: false

      add :participant_key, :string, null: false

      timestamps(type: :utc_datetime)
    end

    # One Vote per Participant per Poll in a Session.
    create unique_index(:votes, [:session_poll_id, :participant_key])
    create index(:votes, [:session_poll_option_id])
  end
end
