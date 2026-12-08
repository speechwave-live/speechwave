defmodule Speechwave.Repo.Migrations.RenameOrgPlanToEnterprise do
  use Ecto.Migration

  # users.plan is a string column backing an Ecto.Enum, so existing rows
  # holding "org" must be rewritten when the enum value is renamed.
  def up do
    execute "UPDATE users SET plan = 'enterprise' WHERE plan = 'org'"
  end

  def down do
    execute "UPDATE users SET plan = 'org' WHERE plan = 'enterprise'"
  end
end
