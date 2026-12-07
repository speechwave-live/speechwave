# Super-admin stats dashboard: reconstructed history, not a snapshot table

**Date:** 2026-07-06

**Decision:** Compute each of the 11 dashboard metrics (`Speechwave.Admin.Stats`)
as a current aggregate `COUNT` plus a 30-day history reconstructed in Elixir by
subtracting/adjusting for within-window events from that current total, rather
than maintaining a daily snapshot table and a scheduler.

**Why:** A snapshot table + cron job is correct at any scale but adds a new
schema and a scheduler before either is needed for a pre-launch, single-admin
page. The reconstruction approach ships with no new tables and keeps only
recently-changed rows in memory when rebuilding history.

**What changed:**
- New `Speechwave.Admin.Stats` context computing total/confirmed/unconfirmed/
  onboarding/suspicious user counts, pro/enterprise/total notification
  signups, and talks/talks-with-sessions/sessions counts.
- `Speechwave.Admin.Chart` renders each 30-day history as a server-side SVG
  (Contex) — no JS charting dependency.
- Admin gating via `SpeechwaveWeb.UserAuth.on_mount(:require_admin, ...)` and
  a `:require_admin` live_session; new `/admin/stats` route.

**Trade-offs / known limitations (accepted, not bugs — see code comments in
`lib/speechwave/admin/stats.ex` for the exact mechanics of each):**

- **"Confirmed" is now monotonic.** Originally inferred from session-token/
  identity existence (volatile — logout deleted the evidence), this was
  fixed on 2026-07-06 by adding a dedicated `users.confirmed_at` column, set
  once on first login and never cleared. See
  `docs/specs/2026-07-06-confirmed-at-column-design.md`.
- **Notification-consent source reattribution.** `Accounts.grant_consent/3`
  updates only the `source` field (not `granted_at`) when an already-granted
  user re-triggers consent via a different source (e.g. clicks "Notify me"
  on the pro tier, then later on the enterprise tier). That user's row then
  moves entirely into the new source's history, backdated to the original
  `granted_at` — misattributing which plan they were interested in during
  the earlier period. `total_signups` (pro + enterprise combined) stays
  accurate throughout; only the pro/enterprise split is affected for users
  who switch. Accepted: this dashboard tracks new notification-interest
  signups, not a full source-change audit log.
- **Notification-consent repeated-toggle undercount.** `grant_consent/3`/
  `revoke_consent/2` overwrite `granted_at`/`revoked_at` in place rather than
  keeping full history, so a user who grants and revokes more than once
  within the 30-day window has earlier cycles overwritten — repeated
  toggling can undercount very old activity.
- **The onboarding/suspicious split is not time-bounded.** Unlike every other
  metric, distinguishing onboarding from suspicious unconfirmed users
  requires every *currently* unconfirmed user's signup date (their age
  bucket can change with no DB write, purely from time passing), so this one
  query scans the full `users` table and materializes the entire
  unconfirmed population into memory. That population grows monotonically
  until the roadmap's "clean up unconfirmed junk users" item is built, so
  this is the one metric whose cost scales with cumulative table history
  rather than recent activity — acceptable at launch scale, worth revisiting
  if a bot-signup flood or long-lived unconfirmed backlog grows it large.
- **Every metric's SQL query is a full base-table scan, not an indexed range
  seek.** No index exists yet on the `inserted_at`/`source`/`context`
  columns these queries filter on, so the "bounded" guarantee above applies
  to the Elixir-side result set, not the underlying SQL scan cost. Cheap at
  today's table sizes (sub-millisecond); see the roadmap for the indexing
  follow-up before this matters at scale.
