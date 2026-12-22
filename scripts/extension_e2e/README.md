# Chrome extension e2e scripts

The Chrome extension's end-to-end suite runs these scripts against a dev server on `main`. The caller is `tests/e2e/support/speechwave.js` in [speechwave-live/chrome-extension](https://github.com/speechwave-live/chrome-extension).

- `seed_active_session.exs <email>` gets or creates the user, creates a Talk and starts a Session. It prints `email=`, `talk_id=`, `talk_slug=` and `session_id=` lines, which the suite parses.
- `cleanup_test_users.exs` deletes every user whose email matches `manual-test-*@example.com`, along with their Talks and Sessions.

The file names, arguments and printed lines are a contract with the extension repo. Change them there in the same piece of work.

`test/scripts/extension_e2e_test.exs` runs both scripts, so renaming a function they call fails `mix test` here.
