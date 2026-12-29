# speechwave — AI Context Map

> **Stack:** phoenix | ecto | unknown | elixir
> **Monorepo:** assets, speechwave-load-test

> 15 routes (3 inferred) + 3 ws | 7 models | 0 components | 1 lib files | 9 env vars | 1 middleware | 140 events | 77% test coverage
> **Token savings:** this file is ~5,800 tokens. Without it, AI exploration would cost ~49,200 tokens. **Saves ~43,400 tokens per conversation.**
> **Last scanned:** 2026-12-29 04:29 — re-run after significant changes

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

- `lib/speechwave/accounts_fixtures.ex` — imported by **31** files
- `lib/speechwave_web/conn_case.ex` — imported by **24** files
- `lib/speechwave/accounts.ex` — imported by **22** files
- `lib/speechwave/talks_fixtures.ex` — imported by **18** files
- `lib/speechwave/repo.ex` — imported by **15** files
- `lib/speechwave/data_case.ex` — imported by **15** files
- `lib/ex_unit/case.ex` — imported by **15** files
- `lib/speechwave/.ex` — imported by **14** files
- `lib/speechwave/accounts/scope.ex` — imported by **13** files
- `lib/speechwave_web/e2_e_case.ex` — imported by **10** files
- `lib/speechwave/deletion_log.ex` — imported by **9** files
- `lib/speechwave/accounts/user.ex` — imported by **7** files
- `lib/speechwave/talks.ex` — imported by **6** files
- `lib/speechwave/plans.ex` — imported by **6** files
- `lib/speechwave/accounts/.ex` — imported by **5** files
- `lib/speechwave_web/user_auth.ex` — imported by **5** files
- `lib/speechwave/talks/talk.ex` — imported by **4** files
- `lib/speechwave/talks/.ex` — imported by **3** files
- `lib/speechwave/reactions/reaction.ex` — imported by **3** files
- `lib/speechwave/talks/session.ex` — imported by **3** files

## Import Map (who imports what)

- `lib/speechwave/accounts_fixtures.ex` ← `test/speechwave/accounts/suspicious_user_reaper_test.exs`, `test/speechwave/accounts_delete_test.exs`, `test/speechwave/accounts_test.exs`, `test/speechwave/admin/consent_export_test.exs`, `test/speechwave/admin/stats_test.exs` +26 more
- `lib/speechwave_web/conn_case.ex` ← `test/speechwave_web/components/layouts_test.exs`, `test/speechwave_web/controllers/admin/consent_export_controller_test.exs`, `test/speechwave_web/controllers/browser_session_controller_test.exs`, `test/speechwave_web/controllers/error_html_test.exs`, `test/speechwave_web/controllers/error_json_test.exs` +19 more
- `lib/speechwave/accounts.ex` ← `lib/speechwave/accounts/suspicious_user_reaper.ex`, `lib/speechwave/data_export.ex`, `lib/speechwave_web/channels/reaction_channel.ex`, `lib/speechwave_web/controllers/browser_session_controller.ex`, `lib/speechwave_web/controllers/dev_login_controller.ex` +17 more
- `lib/speechwave/talks_fixtures.ex` ← `test/e2e/participant_reconnect_test.exs`, `test/e2e/reaction_flow_test.exs`, `test/e2e/session_analytics_test.exs`, `test/speechwave/accounts_delete_test.exs`, `test/speechwave/admin/consent_export_test.exs` +13 more
- `lib/speechwave/repo.ex` ← `lib/speechwave/accounts.ex`, `lib/speechwave/admin/consent_export.ex`, `lib/speechwave/admin/stats.ex`, `lib/speechwave/data_export.ex`, `lib/speechwave/reactions.ex` +10 more
- `lib/speechwave/data_case.ex` ← `test/scripts/extension_e2e_test.exs`, `test/speechwave/accounts/suspicious_user_reaper_test.exs`, `test/speechwave/accounts_delete_test.exs`, `test/speechwave/accounts_test.exs`, `test/speechwave/admin/consent_export_test.exs` +10 more
- `lib/ex_unit/case.ex` ← `test/speechwave/admin/chart_test.exs`, `test/speechwave/admin/csv_test.exs`, `test/speechwave/api_version_test.exs`, `test/speechwave/current_slides_test.exs`, `test/speechwave/data_export_cooldown_test.exs` +10 more
- `lib/speechwave/.ex` ← `lib/speechwave_web/live/pricing_live.ex`, `lib/speechwave_web/live/session_analytics_live.ex`, `lib/speechwave_web/live/talk_live.ex`, `priv/repo/reset_password.exs`, `priv/repo/seeds.exs` +9 more
- `lib/speechwave/accounts/scope.ex` ← `lib/speechwave/data_export.ex`, `lib/speechwave/talks.ex`, `lib/speechwave_web/user_auth.ex`, `scripts/extension_e2e/seed_active_session.exs`, `scripts/manual_tests/seed_screenshots.exs` +8 more
- `lib/speechwave_web/e2_e_case.ex` ← `test/e2e/account_settings_test.exs`, `test/e2e/dashboard_test.exs`, `test/e2e/email_consent_test.exs`, `test/e2e/participant_reconnect_test.exs`, `test/e2e/reaction_flow_test.exs` +5 more

---

# Events & Queues

## eventemitter

- `PROVIDER_READY` [event] — `docs/internal/mentimeter_pricing_files/0bsiuk3p8ni7w.js`
- `PROVIDER_ERROR` [event] — `docs/internal/mentimeter_pricing_files/0bsiuk3p8ni7w.js`
- `return this` [event] — `docs/internal/mentimeter_pricing_files/0c0hxoamwjsbw.js`
- `unhandledRejection` [event] — `docs/internal/mentimeter_pricing_files/0c0hxoamwjsbw.js`
- `rejectionHandled` [event] — `docs/internal/mentimeter_pricing_files/0c0hxoamwjsbw.js`
- `beforeAddBreadcrumb` [event] — `docs/internal/mentimeter_pricing_files/0rm0ljhp9suu1.js`
- `preprocessEvent` [event] — `docs/internal/mentimeter_pricing_files/0rm0ljhp9suu1.js`
- `uncaughtException` [event] — `docs/internal/mentimeter_pricing_files/0rm0ljhp9suu1.js`
- `applyFrameMetadata` [event] — `docs/internal/mentimeter_pricing_files/1q2n05ofkqvy7.js`
- `createDsc` [event] — `docs/internal/mentimeter_pricing_files/1q2n05ofkqvy7.js`
- `beforeIdleSpanEnd` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `spanStart` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `beforeStartNavigationSpan` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `afterStartPageLoadSpan` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `spanEnd` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `beforeOutgoingRequestSpan` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `idleSpanEnableAutoFinish` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `startNavigationSpan` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `startPageLoadSpan` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `endPageloadSpan` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `beforeSampling` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `flush` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `afterSpanEnd` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `flushTraceSpans` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `afterSegmentSpanEnd` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `preprocessSpan` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `processSegmentSpan` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `processSpan` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `prepareSpanScope` [event] — `docs/internal/mentimeter_pricing_files/2d8faubippoh8.js`
- `beforeSendEvent` [event] — `docs/internal/mentimeter_pricing_files/3x3hs-snf5v4w.js`
- `afterSendEvent` [event] — `docs/internal/mentimeter_pricing_files/3x3hs-snf5v4w.js`
- `beforeSendSession` [event] — `docs/internal/mentimeter_pricing_files/3x3hs-snf5v4w.js`
- `beforeEnvelope` [event] — `docs/internal/mentimeter_pricing_files/3x3hs-snf5v4w.js`
- `afterEnvelope` [event] — `docs/internal/mentimeter_pricing_files/3x3hs-snf5v4w.js`
- `postprocessEvent` [event] — `docs/internal/mentimeter_pricing_files/3x3hs-snf5v4w.js`
- `beforeOutgoingRequestBreadcrumb` [event] — `docs/internal/mentimeter_pricing_files/3x3hs-snf5v4w.js`
- `transition${s}` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `slideResetTransition${s}` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `slideChangeTransition${s}` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `slideNextTransition${s}` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `slidePrevTransition${s}` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `touchStart` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `touchMoveOpposite` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `touchMove` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `sliderFirstMove` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `sliderMove` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `touchEnd` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `tap click` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `doubleTap doubleClick` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `setTranslate` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `slidesLengthChange` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `snapGridLengthChange` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `slidesGridLengthChange` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `slidesUpdated` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `reachBeginning toEdge` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `reachEnd toEdge` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `fromEdge` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `progress` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `snapIndexChange` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `activeIndexChange` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `realIndexChange` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `slideChange` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `beforeTransitionStart` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `transitionEnd` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `transitionStart` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `setTransition` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `beforeSlideChangeStart` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `beforeLoopFix` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `loopFix` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `_beforeBreakpoint` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `breakpoint` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `_swiper` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `enable` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `disable` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `_containerClasses` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `_slideClass` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `_slideClasses` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `update` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `changeDirection` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `beforeInit` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `init` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `afterInit` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `beforeDestroy` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `destroy` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `_virtualUpdated` [event] — `docs/internal/slido_pricing_files/5654-49df5e9b3013ba92.js`
- `C,a` [event] — `docs/internal/slido_pricing_files/9140.701e76f3f1f0e55a.js`
- `set` [event] — `docs/internal/slido_pricing_files/_app-fce959729fd67c81.js`
- `get` [event] — `docs/internal/slido_pricing_files/_app-fce959729fd67c81.js`
- `delete` [event] — `docs/internal/slido_pricing_files/_app-fce959729fd67c81.js`
- `clear` [event] — `docs/internal/slido_pricing_files/_app-fce959729fd67c81.js`
- `setasync` [event] — `docs/internal/slido_pricing_files/_app-fce959729fd67c81.js`
- `getasync` [event] — `docs/internal/slido_pricing_files/_app-fce959729fd67c81.js`
- `deleteasync` [event] — `docs/internal/slido_pricing_files/_app-fce959729fd67c81.js`
- `clearasync` [event] — `docs/internal/slido_pricing_files/_app-fce959729fd67c81.js`
- `fn` [event] — `docs/internal/slido_pricing_files/_app-fce959729fd67c81.js`
- `+t.join(` [event] — `docs/internal/slido_pricing_files/_app-fce959729fd67c81.js`
- `routeChangeStart` [event] — `docs/internal/slido_pricing_files/_app-fce959729fd67c81.js`
- `routeChangeComplete` [event] — `docs/internal/slido_pricing_files/_app-fce959729fd67c81.js`
- `dragEnter` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `uploadprogress` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `removedfile` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `canceled` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `complete` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `queuecomplete` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `dragstart` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `dragenter` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `dragover` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `dragleave` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `dragend` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `totaluploadprogress` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `maxfilesreached` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `drop` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `paste` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `maxfilesexceeded` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `addedfile` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `reset` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `thumbnail` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `processing` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `processingmultiple` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `canceledmultiple` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `sending` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `sendingmultiple` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `success` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `successmultiple` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `completemultiple` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `errormultiple` [event] — `docs/internal/slido_pricing_files/dropzone.js`
- `spanend` [event] — `docs/internal/slido_pricing_files/main-05370d942c3aa2fe.js`
- `routeChangeError` [event] — `docs/internal/slido_pricing_files/main-05370d942c3aa2fe.js`
- `hashChangeStart` [event] — `docs/internal/slido_pricing_files/main-05370d942c3aa2fe.js`
- `hashChangeComplete` [event] — `docs/internal/slido_pricing_files/main-05370d942c3aa2fe.js`
- `beforeHistoryChange` [event] — `docs/internal/slido_pricing_files/main-05370d942c3aa2fe.js`
- `r` [event] — `docs/internal/slido_pricing_files/main-05370d942c3aa2fe.js`

## bullmq

- `arguments` [queue] — `docs/internal/mentimeter_pricing_files/gtm(1).js`

## redis-pub-sub

- `audience:#{talk.slug}` [channel] — `lib/speechwave_web/live/talk_live.ex`
- `slides:#{talk.slug}` [channel] — `lib/speechwave_web/live/talk_live.ex`
- `audience:#{a}` [channel] — `test/speechwave/reaction_batcher_test.exs`
- `audience:#{b}` [channel] — `test/speechwave/reaction_batcher_test.exs`
- `speakers:#{user.id}` [channel] — `test/speechwave_web/channels/reaction_channel_test.exs`
- `reactions:#{talk.slug}` [channel] — `test/speechwave_web/live/talk_live_test.exs`
- `user:#{user.id}:disconnect` [channel] — `test/speechwave_web/live/user_live/settings_test.exs`

---

# Test Coverage

> **77%** of routes and models are covered by tests
> 68 test files found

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

## Covered Models

- User
- UserConsent
- UserIdentity
- UserToken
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