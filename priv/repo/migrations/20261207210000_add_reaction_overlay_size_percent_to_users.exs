defmodule Speechwave.Repo.Migrations.AddReactionOverlaySizePercentToUsers do
  use Ecto.Migration

  # Expand step of a two-step rename of users.overlay_size_percent. A plain
  # rename would break the old release for the moments it keeps running
  # during a rolling deploy, because it still reads the old column. So this
  # release adds the new column, copies the data, and keeps the old column
  # in place, unused by the new code.
  #
  # The old release only writes the old column, so a trigger mirrors those
  # writes into the new one. Without it, a size saved on the old release
  # during the overlap would be lost. The contract step (a later release)
  # must drop the trigger and then the old column.
  def up do
    alter table(:users) do
      add :reaction_overlay_size_percent, :integer
    end

    execute "UPDATE users SET reaction_overlay_size_percent = overlay_size_percent"

    execute """
    CREATE TRIGGER users_mirror_overlay_size_percent
    AFTER UPDATE OF overlay_size_percent ON users
    BEGIN
      UPDATE users SET reaction_overlay_size_percent = NEW.overlay_size_percent
      WHERE id = NEW.id;
    END
    """
  end

  def down do
    execute "DROP TRIGGER IF EXISTS users_mirror_overlay_size_percent"
    execute "UPDATE users SET overlay_size_percent = reaction_overlay_size_percent"

    alter table(:users) do
      remove :reaction_overlay_size_percent
    end
  end
end
