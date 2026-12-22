# Chrome extension e2e fixture: seeds a Talk with one Active session and no
# reactions. See README.md in this folder.
#
# Usage: mix run scripts/extension_e2e/seed_active_session.exs <email>
#
# Prints email=, talk_id=, talk_slug= and session_id= lines on stdout. The
# extension suite parses those lines, so their names are part of its contract.

alias Speechwave.{Accounts, Talks}
alias Speechwave.Accounts.Scope

[email | _] = System.argv()

{:ok, user} = Accounts.get_or_create_user_by_email(email)
scope = Scope.for_user(user)

title = "manual-test-#{System.system_time(:second)}"
slug = Talks.generate_slug(title)
{:ok, talk} = Talks.create_talk(scope, %{title: title, slug: slug})

{:ok, session} = Talks.start_session(talk)

IO.puts("email=#{email}")
IO.puts("talk_id=#{talk.id}")
IO.puts("talk_slug=#{talk.slug}")
IO.puts("session_id=#{session.id}")
