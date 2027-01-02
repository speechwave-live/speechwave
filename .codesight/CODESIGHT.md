# speechwave — AI Context Map

> **Stack:** phoenix | ecto | unknown | elixir
> **Monorepo:** assets, speechwave-load-test

> 15 routes (3 inferred) + 3 ws | 12 models | 0 components | 1 lib files | 9 env vars | 1 middleware | 7 events | 85% test coverage
> **Token savings:** this file is ~2,800 tokens. Without it, AI exploration would cost ~25,200 tokens. **Saves ~22,400 tokens per conversation.**
> **Last scanned:** 2027-01-01 23:52 — re-run after significant changes

---

# Routes

- `GET` `/` [auth] ✓
- `GET` `/health` [auth] ✓
- `GET` `/terms` [auth] ✓
- `GET` `/privacy` [auth] ✓
- `DELETE` `/users/account` [auth] ✓
- `POST` `/users/settings/export` [auth] ✓
- `GET` `/consent-export` [auth]
- `GET` `/users/sign-in-link/:token` params(token) [auth]
- `DELETE` `/users/sign-out` [auth] ✓
- `GET` `/users/log-in` [auth] ✓
- `DELETE` `/users/log-out` [auth] ✓
- `GET` `/:provider` params(provider) [auth]
- `GET` `/:provider/callback` params(provider) [auth]
- `GET` `/login` [auth]
- `POST` `/login` [auth]

## WebSocket Events

- `WS` `open` — `scripts/load_test/audience_load.mjs`
- `WS` `error` — `scripts/load_test/audience_load.mjs`
- `WS` `message` — `scripts/load_test/audience_load.mjs`

---

# Schema

### User
- email: string
- authenticated_at: timestamp
- api_key: string
- plan: enum
- is_admin: boolean
- confirmed_at: timestamp
- welcomed_at: timestamp
- reaction_overlay_size_percent: integer
- fireworks_enabled: boolean
- customize_reaction_overlay_size: boolean
- _relations_: identities: has_many(Speechwave.Accounts.UserIdentity)

### UserConsent
- consent_type: string
- granted: boolean
- granted_at: timestamp
- source: string
- revoked_at: timestamp
- user_id: integer (fk)
- _relations_: user: belongs_to(User)

### UserIdentity
- provider: string
- uid: string
- user_id: integer (fk)
- _relations_: user: belongs_to(Speechwave.Accounts.User)

### UserToken
- token: bytes
- context: string
- sent_to: string
- authenticated_at: timestamp
- user_id: integer (fk)
- _relations_: user: belongs_to(Speechwave.Accounts.User)

### Poll
- title: string
- title_key: string
- talk_id: integer (fk)
- _relations_: talk: belongs_to(Speechwave.Talks.Talk), options: has_many(PollOption)

### PollOption
- position: integer
- text: string
- poll_id: integer (fk)
- _relations_: poll: belongs_to(Speechwave.Polls.Poll)

### SessionPoll
- poll_id: integer (fk)
- title: string
- slide_number: integer
- opened_at: timestamp
- talk_session_id: integer (fk)
- _relations_: talk_session: belongs_to(Speechwave.Talks.Session), options: has_many(SessionPollOption)

### SessionPollOption
- poll_option_id: integer (fk)
- position: integer
- text: string
- session_poll_id: integer (fk)
- _relations_: session_poll: belongs_to(Speechwave.Polls.SessionPoll)

### Vote
- participant_key: string
- session_poll_id: integer (fk)
- session_poll_option_id: integer (fk)
- _relations_: session_poll: belongs_to(Speechwave.Polls.SessionPoll), session_poll_option: belongs_to(Speechwave.Polls.SessionPollOption)

### Reaction
- emoji: string
- slide_number: integer
- participant_key: string
- talk_session_id: integer (fk)
- _relations_: talk_session: belongs_to(Speechwave.Talks.Session)

### Session
- label: string
- started_at: timestamp
- ended_at: timestamp
- participant_limit_hit_at: timestamp
- talk_id: integer (fk)
- _relations_: talk: belongs_to(Speechwave.Talks.Talk), reactions: has_many(Speechwave.Reactions.Reaction)

### Talk
- title: string
- slug: string
- user_id: integer (fk)
- _relations_: user: belongs_to(Speechwave.Accounts.User), talk_sessions: has_many(Speechwave.Talks.Session)

---

# Libraries

- `assets/js/participant_key.js` — function participantKey: (talkSlug) => void

---

# Config

## Environment Variables

- `ADMIN_PASSWORD` (has default) — .env
- `GITHUB_CLIENT_ID` (has default) — .env
- `GITHUB_CLIENT_SECRET` (has default) — .env
- `GOOGLE_CLIENT_ID` (has default) — .env
- `GOOGLE_CLIENT_SECRET` (has default) — .env
- `MICROSOFT_CLIENT_ID` (has default) — .env
- `MICROSOFT_CLIENT_SECRET` (has default) — .env
- `MICROSOFT_TENANT_ID` (has default) — .env
- `NODE_ENV` **required** — assets/js/app.js

## Config Files

- `Dockerfile`
- `fly.toml`

---

# Middleware

## custom
- fly_db_migrate — `docs/fly_db_migrate.md`

---

# Dependency Graph

## Most Imported Files (change these carefully)

- `lib/speechwave/accounts_fixtures.ex` — imported by **33** files
- `lib/speechwave_web/conn_case.ex` — imported by **28** files
- `lib/speechwave/accounts.ex` — imported by **23** files
- `lib/speechwave/talks_fixtures.ex` — imported by **23** files
- `lib/speechwave/repo.ex` — imported by **19** files
- `lib/ex_unit/case.ex` — imported by **19** files
- `lib/speechwave/accounts/scope.ex` — imported by **17** files
- `lib/speechwave/data_case.ex` — imported by **16** files
- `lib/speechwave/.ex` — imported by **15** files
- `lib/speechwave_web/e2_e_case.ex` — imported by **12** files
- `lib/speechwave/talks.ex` — imported by **11** files
- `lib/speechwave/deletion_log.ex` — imported by **9** files
- `lib/speechwave/plans.ex` — imported by **8** files
- `lib/speechwave/accounts/user.ex` — imported by **7** files
- `lib/speechwave/accounts/.ex` — imported by **5** files
- `lib/speechwave/reactions/reaction.ex` — imported by **5** files
- `lib/speechwave/talks/talk.ex` — imported by **5** files
- `lib/speechwave_web/user_auth.ex` — imported by **5** files
- `lib/speechwave/polls.ex` — imported by **4** files
- `lib/speechwave/talks/session.ex` — imported by **4** files

## Import Map (who imports what)

- `lib/speechwave/accounts_fixtures.ex` ← `test/speechwave/accounts/suspicious_user_reaper_test.exs`, `test/speechwave/accounts_delete_test.exs`, `test/speechwave/accounts_test.exs`, `test/speechwave/admin/consent_export_test.exs`, `test/speechwave/admin/stats_test.exs` +28 more
- `lib/speechwave_web/conn_case.ex` ← `test/speechwave_web/canonical_host_test.exs`, `test/speechwave_web/components/layouts_test.exs`, `test/speechwave_web/controllers/admin/consent_export_controller_test.exs`, `test/speechwave_web/controllers/browser_session_controller_test.exs`, `test/speechwave_web/controllers/error_html_test.exs` +23 more
- `lib/speechwave/accounts.ex` ← `lib/speechwave/accounts/suspicious_user_reaper.ex`, `lib/speechwave/data_export.ex`, `lib/speechwave_web/channels/reaction_channel.ex`, `lib/speechwave_web/controllers/browser_session_controller.ex`, `lib/speechwave_web/controllers/dev_login_controller.ex` +18 more
- `lib/speechwave/talks_fixtures.ex` ← `test/e2e/participant_reconnect_test.exs`, `test/e2e/polls_test.exs`, `test/e2e/reaction_flow_test.exs`, `test/e2e/session_analytics_test.exs`, `test/e2e/voting_test.exs` +18 more
- `lib/speechwave/repo.ex` ← `lib/speechwave/accounts.ex`, `lib/speechwave/admin/consent_export.ex`, `lib/speechwave/admin/stats.ex`, `lib/speechwave/data_export.ex`, `lib/speechwave/polls.ex` +14 more
- `lib/ex_unit/case.ex` ← `test/speechwave/admin/chart_test.exs`, `test/speechwave/admin/csv_test.exs`, `test/speechwave/api_version_test.exs`, `test/speechwave/current_slides_test.exs`, `test/speechwave/data_export_cooldown_test.exs` +14 more
- `lib/speechwave/accounts/scope.ex` ← `lib/speechwave/data_export.ex`, `lib/speechwave/polls.ex`, `lib/speechwave/talks.ex`, `lib/speechwave_web/user_auth.ex`, `scripts/extension_e2e/seed_active_session.exs` +12 more
- `lib/speechwave/data_case.ex` ← `test/scripts/extension_e2e_test.exs`, `test/speechwave/accounts/suspicious_user_reaper_test.exs`, `test/speechwave/accounts_delete_test.exs`, `test/speechwave/accounts_test.exs`, `test/speechwave/admin/consent_export_test.exs` +11 more
- `lib/speechwave/.ex` ← `lib/speechwave_web/live/pricing_live.ex`, `lib/speechwave_web/live/session_analytics_live.ex`, `lib/speechwave_web/live/talk_live.ex`, `priv/repo/reset_password.exs`, `priv/repo/seeds.exs` +10 more
- `lib/speechwave_web/e2_e_case.ex` ← `test/e2e/account_settings_test.exs`, `test/e2e/dashboard_test.exs`, `test/e2e/email_consent_test.exs`, `test/e2e/participant_reconnect_test.exs`, `test/e2e/polls_test.exs` +7 more

---

# Events & Queues

- `audience:#{talk.slug}` [channel] — `lib/speechwave_web/live/talk_live.ex`
- `slides:#{talk.slug}` [channel] — `lib/speechwave_web/live/talk_live.ex`
- `audience:#{a}` [channel] — `test/speechwave/reaction_batcher_test.exs`
- `audience:#{b}` [channel] — `test/speechwave/reaction_batcher_test.exs`
- `speakers:#{user.id}` [channel] — `test/speechwave_web/channels/reaction_channel_test.exs`
- `reactions:#{talk.slug}` [channel] — `test/speechwave_web/live/talk_live_test.exs`
- `user:#{user.id}:disconnect` [channel] — `test/speechwave_web/live/user_live/settings_test.exs`

---

# Test Coverage

> **85%** of routes and models are covered by tests
> 80 test files found

## Covered Routes

- GET:/
- GET:/health
- GET:/terms
- GET:/privacy
- DELETE:/users/account
- POST:/users/settings/export
- DELETE:/users/sign-out
- GET:/users/log-in
- DELETE:/users/log-out
- WS:error
- WS:message

## Covered Models

- User
- UserConsent
- UserIdentity
- UserToken
- Poll
- PollOption
- SessionPoll
- SessionPollOption
- Vote
- Reaction
- Session
- Talk

---

# Git Hooks

> **Note for agents:** These hooks fire automatically on git operations and will block the operation if they fail.

## `pre-commit` — raw git hook

- **npx**: `npx codesight --wiki -o .codesight`
- **git**: `git add .codesight/`

## `pre-push` — raw git hook

- **echo**: `echo "Running Credo to check for code consistency..."`
- **mix**: `mix credo --strict --all`
- **CREDO_EXIT_CODE=$?**: `CREDO_EXIT_CODE=$?`
- **if**: `if [ $CREDO_EXIT_CODE -ne 0 ]; then`
- **echo**: `echo "Credo found issues."`
- **echo**: `echo "Run `credo --strict --all --format json` for details."`
- **echo**: `echo "Please fix them before pushing!"`
- **exit**: `exit 1`
- **fi**: `fi`
- **echo**: `echo "No issues found by Credo. Proceeding with push."`
- **exit**: `exit 0`

_Source: .git/hooks/pre-commit, .git/hooks/pre-push_

---

_Generated by [codesight](https://github.com/Houseofmvps/codesight) — see your codebase clearly_