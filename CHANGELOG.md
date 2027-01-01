# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Security

- Updated the packages the server is built on, including the web server, the sign-in library and the database library, to versions with the latest security fixes.

### Changed

- Comparing two sessions now always shows the earlier one first, whichever session you opened the comparison from.

### Fixed

- Links that start with www.speechwave.live now take you to the same page on speechwave.live. Before, the page loaded at the www address, but the server refused its live connection.
- Comparing two sessions with exactly the same reactions no longer shows the same session label above both columns.
- The database is now backed up as soon as a speaker stops a session. The hourly backup also catches up shortly after the server wakes from being suspended, where before it could wait up to another hour.
- Reactions from people who join in the middle of a slide, or whose page reloads or reconnects, now count toward the slide being shown. Before, session analytics listed them under General until the speaker changed slides.
- The hourly database backup no longer fails when the connection to storage has dropped since the last one. It now tries the upload again.
- Text on the participant page is readable again. "Tap to react", the line under the talk title and the message shown when a talk is full were pale gray on a near-white background.
- The privacy policy now says correctly when the Chrome extension sends the current slide number. It sends it whenever it's connected to a talk, not only while a session is active. The extension itself hasn't changed.

## [0.10.0] - 2026-12-22

### Security

- The server log no longer contains your API key. Before, the Chrome extension's key was written to the log every time it connected to a talk. If you use the extension, regenerate your key in Settings once this release is live, then paste the new one into the extension.

### Changed

- Each setting in Extension settings now has its own heading and a short description. The reaction overlay size description tells you the default size, and its checkbox is now "Use a custom size". The description under Fireworks explains what the animation does, and its checkbox is now "Play Fireworks".
- API version 2 now uses `fireworks_*` instead of `firework_*` for the five tuning keys of the fireworks animation that the server sends the Chrome extension when it connects. Version 1 hasn't changed, so the extension on the Chrome Web Store today (1.0.1) needs no update.

### Removed

- The old `/users/magic_link` address for sign-in links is gone. It only served links emailed before 0.9.0, and those expired 15 minutes after they were sent.

## [0.9.0] - 2026-12-08

Most of this release renames things so the site, the Chrome extension and the docs all use the same words for the same ideas. Nothing works differently, but a lot of labels and a few addresses changed.

### Added

- The Chrome extension can now tell the server which API version it speaks when it connects. Version 2 uses the new names for the reaction overlay size settings, and for the reasons a connection is refused (`connection_limit_reached` and `monthly_session_limit_reached`). An extension that doesn't say which version it speaks gets version 1, which is unchanged. That includes the extension on the Chrome Web Store today (1.0.1), so it needs no update.

### Changed

- The site now says "sign in" and "sign out" instead of "log in" and "log out", and "sign-in link" instead of "magic link". The sign-in page moved to `/users/sign-in`. The old `/users/log-in` address redirects there, and sign-in links in emails sent before this release still work. You stay signed in through the upgrade.
- "Browser extension" is now "Chrome extension" everywhere it appears, including the pricing page, dashboard, settings and terms.
- In settings, "Presentation overlay" is now "Extension settings". Its options are now "Customize reaction overlay size", "Reaction overlay size" and "Fireworks".
- In session analytics, "Reactions over time" is now "Reaction timeline", "Top reaction" is now "Top emoji", and the count of people who reacted is called "Reacting participants".
- On the dashboard, the participant limit row now reads "Participant limit per talk", the limit warning now says "Monthly session limit reached", and each talk shows its "Talk slug for the Chrome extension".
- When a talk is full, the participant page now says "This talk has reached its participant limit" instead of "This talk is full".
- The privacy policy and terms now use the same words as the rest of the site: speakers, participants, the participant page and sign-in links. What we collect and how we use it hasn't changed.
- The data export's `format_version` is now 3. The values are the same as before, but some names changed:
  - The `sign_in_providers` list is now called `identities`, and each entry has the same fields as before.
  - `account.overlay_size_percent` is now called `account.reaction_overlay_size_percent`.
  - In each session's reaction summary, `audience_size` is now called `reacting_participants`.
  - The `org` plan is now called `enterprise`.
- For admins, "Email consent export" is now "Consent export", and the consent source `login` is now `sign_in`, including in existing records. The suspicious users chart now reads "Suspicious users deleted per day".

### Fixed

- The pricing page now lists the data export as a Free plan feature. Every plan can download its data, but the page listed it as a Pro feature.

## [0.8.0] - 2026-11-27

### Changed

- The start and end time at the top of a session's analytics page now show in your own time zone, with the zone named. Before, they were shown in UTC with no label.

### Fixed

- The admin stats page no longer shows "could not read" for the suspicious deletions strip when a deletion is being saved at the same moment. It now waits up to 5 seconds per read for the save to finish.

## [0.7.0] - 2026-11-19

### Changed

- Audience phones now receive reactions in one batch every quarter second instead of one message per reaction. In load tests at the same load, CPU use fell to about a third, every reaction was delivered, and no pages crashed. Before, busy runs lost 17 to 23 percent of reactions. The emoji you tap can appear up to 250 ms later than before. The extension still gets one message per reaction and needs no update.
- If more than 50 reactions arrive in one quarter second, audience phones show a random sample of 50.

### Fixed

- A database timeout while saving a reaction no longer crashes the page of the person who tapped. The reaction still floats up for everyone, and the failure is logged and counted. The reaction is missing from session analytics.
- An audience page that reconnects after a new version has been deployed now reloads instead of running the old JavaScript.
- Each reaction no longer repeats an expensive key derivation to identify the audience member.

## [0.6.0] - 2026-11-16

### Added

- Session analytics now has a reaction timeline. It shows how many reactions came in over the course of the session, marks the peak, and marks where each slide got its first reaction.
- The session analytics page tells you when a talk reached its participant limit.
- Each slide in the session analytics now shows how many people reacted to it.

### Changed

- The charting library is now downloaded only on the session analytics page. Other pages, including the audience reaction page on phones, load about 180 KB less JavaScript.
- Free plan talks now limit the audience to 15 people connected at once, as the pricing page says. Before, only the speaker's own connections were limited. A person whose connection drops keeps their place for 30 seconds.
- The extension now allows up to 3 connections per account at once, across all talks.

### Fixed

- The session comparison page now only compares sessions of the same talk. Before, someone who guessed another account's session number could see that session's label and emoji counts.
- "Download my data" is now a button that sends a POST request instead of a link.
- If we fail to build or send your data download, you no longer have to wait out the five-minute cooldown, even when the failure is a throw or exit rather than an error.
- Identities in the data export now always appear in the same order.

## [0.5.0] - 2026-10-26

### Added

- You can now download a copy of your data from Settings ("Download my data"). You get a zip with your account details, identities, consent records, talks and sessions, and the number of reactions each session received, as JSON with a schema and a README. It leaves out your API key and login tokens, and individual audience reactions. You can request a new download every five minutes.
- Accounts that never confirm a login are now deleted automatically after 15 days, by a daily sweep.
- Admins see a deletions strip on the Suspicious Users card of the stats page, with a small bar chart of automatic deletions per day for the last 30 days.

### Changed

- The privacy policy now has a data retention section, covers the data download, and names the hosting and email providers that keep their own logs.
- The deletion log now records the reason for every deletion, so admins can tell self-service deletions from automatic ones.

## [0.4.0] - 2026-10-19

Version 0.3.0 was tagged but never deployed, so its changes below go live with this release.

### Added

- New users see a short welcome banner when they first sign in, with a link to the Getting Started guide. The close button hides it right away and it does not come back.
- The session analytics page shows how many people reacted, the top slide and the top reaction.
- The reaction page now creates a random ID in the audience member's browser, so the analytics can count people instead of just reactions. The server stores only a one-way hash of it combined with the session, so nothing links a person across sessions. The privacy policy describes it.

### Changed

- Speechwave now always uses the light theme, including on the session analytics page.

### Fixed

- The Settings page no longer scrolls sideways on phone-sized screens.

## [0.3.0] - 2026-10-16

### Added

- You can now delete your own account from Settings (Danger zone). After you type your email to confirm, your account and everything in it (talks, sessions, reactions, consents and identities) is removed immediately and you are signed out. Admin accounts can't be deleted from Settings.
- Admins can download a CSV of marketing email consents from the stats page, for the last month or any time range.

### Changed

- The privacy policy and terms now describe account deletion and say deleted data leaves our backups within 30 days. An anonymous account identifier is kept for up to 30 days so that a deleted account can't be restored from a backup.
- Flash messages now appear on the home, terms and privacy pages, so "Logged out successfully." shows after signing out.

## [0.2.0] - 2026-09-18

### Added

- Account Settings page: you can now set the Chrome extension's emoji overlay size as a percentage of slide coverage, and toggle the fireworks burst animation, instead of being stuck with whatever's hardcoded into the extension.

### Changed

- The Chrome extension's animation-tuning constants (overlay sizing, fireworks thresholds, and similar) are now delivered from the backend via the reactions channel's join reply, so they can be adjusted with a backend deploy instead of a new Chrome Web Store submission.
- Updated the privacy policy to disclose that the Chrome extension stores your API key locally in the browser and sends the current Google Slides slide number to the server while a session is active, so reactions can be attributed to the right slide.

## [0.1.2] - 2026-07-16

### Fixed

- Starting a session now always begins a fresh one, instead of sometimes silently resuming a session left open from a previous day. Previously, if the browser extension was never explicitly stopped (e.g. a laptop closed mid-presentation), clicking "Start Session" later would reattach to that stale session rather than create a new one, forcing an extra "Stop" then "Start" to get a clean session — as reported by a user who ran into this the day after forgetting to stop.
- Sessions left open for more than 4 hours are now closed automatically in the background. Previously, a session that was never explicitly stopped stayed "active" indefinitely, which also meant it never counted toward the monthly session limit since only completed sessions are counted — this closes that gap.

## [0.1.1] - 2026-07-14

### Fixed

- Reactions sent while the presenter had left Google Slides presentation mode (e.g. switching back to the editor mid-session) were misattributed to whichever slide was shown last, instead of falling into the general "no slide" pool.

## [0.1.0] - 2026-07-07

Initial public release.
