defmodule Speechwave.Repo.Migrations.AddReactionOverlaySizePercentToUsers do
  use Ecto.Migration

  # Expand step of a two-step rename of users.overlay_size_percent. A plain
  # rename would break the old release for the moments it keeps running
  # during a rolling deploy, because it still reads the old column. So this
  # release adds the new column and copies the data, and the old column stays
  # in place, unused. A later release drops it once no old code can be running.
  def up do
    alter table(:users) do
      add :reaction_overlay_size_percent, :integer
    end

    execute "UPDATE users SET reaction_overlay_size_percent = overlay_size_percent"
  end

  def down do
    alter table(:users) do
      remove :reaction_overlay_size_percent
    end
  end
end
