defmodule Speechwave.Repo.Migrations.DropOverlaySizePercentFromUsers do
  use Ecto.Migration

  # Contract step of the two-step rename of users.overlay_size_percent (the
  # expand step is AddReactionOverlaySizePercentToUsers). The release that
  # stopped using the old column has shipped, so no running code reads or
  # writes it anymore.
  #
  # The trigger goes first: SQLite refuses to drop a column that a trigger
  # still references.
  def up do
    execute "DROP TRIGGER IF EXISTS users_mirror_overlay_size_percent"

    alter table(:users) do
      remove :overlay_size_percent
    end
  end

  # Restores the state the expand step left behind: the old column, filled
  # from the new one, with the mirror trigger back in place.
  def down do
    alter table(:users) do
      add :overlay_size_percent, :integer
    end

    execute "UPDATE users SET overlay_size_percent = reaction_overlay_size_percent"

    execute """
    CREATE TRIGGER users_mirror_overlay_size_percent
    AFTER UPDATE OF overlay_size_percent ON users
    BEGIN
      UPDATE users SET reaction_overlay_size_percent = NEW.overlay_size_percent
      WHERE id = NEW.id;
    END
    """
  end
end
