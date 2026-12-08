defmodule Speechwave.Repo.Migrations.RenameAudienceIdToParticipantKeyOnReactions do
  use Ecto.Migration

  # Glossary alignment (#11): the per-device id is a Participant's key, and
  # "audience" is never counted. Values are untouched, so existing sessions
  # keep their reacting-participant counts.
  def change do
    rename table(:reactions), :audience_id, to: :participant_key
  end
end
