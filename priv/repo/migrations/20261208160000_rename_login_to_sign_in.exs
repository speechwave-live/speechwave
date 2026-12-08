defmodule Speechwave.Repo.Migrations.RenameLoginToSignIn do
  use Ecto.Migration

  # GLOSSARY.md says "Sign in", not "log in". Two stored string values used the
  # old word: the sign-in link token context in users_tokens, and the consent
  # source recorded when someone ticked the marketing box on the sign-in page.
  def up do
    execute "UPDATE users_tokens SET context = 'sign_in' WHERE context = 'login'"
    execute "UPDATE user_consents SET source = 'sign_in' WHERE source = 'login'"
  end

  def down do
    execute "UPDATE users_tokens SET context = 'login' WHERE context = 'sign_in'"
    execute "UPDATE user_consents SET source = 'login' WHERE source = 'sign_in'"
  end
end
