defmodule Speechwave.Repo.Migrations.RenameSessionContextToBrowserSession do
  use Ecto.Migration

  # GLOSSARY.md reserves "Session" for one live run of a Talk and calls a
  # signed-in browser a Browser session. The users_tokens context that
  # stores them was "session". Renaming it in place keeps everyone signed in.
  def up do
    execute "UPDATE users_tokens SET context = 'browser_session' WHERE context = 'session'"
  end

  def down do
    execute "UPDATE users_tokens SET context = 'session' WHERE context = 'browser_session'"
  end
end
