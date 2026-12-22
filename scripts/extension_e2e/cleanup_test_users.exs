# Chrome extension e2e cleanup: deletes every user the suite created (emails
# matching manual-test-*@example.com), along with their Talks and Sessions.
# See README.md in this folder.
#
# Usage: mix run scripts/extension_e2e/cleanup_test_users.exs

alias Speechwave.{Accounts.User, Repo}
import Ecto.Query

{count, _} = Repo.delete_all(from u in User, where: like(u.email, "manual-test-%@example.com"))
IO.puts("Deleted #{count} manual-test user(s).")
