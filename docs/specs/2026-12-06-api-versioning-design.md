# API versioning for the Chrome extension

Spans three repos: the server (`speechwave-live/speechwave`), the Chrome extension (`speechwave-live/chrome-extension`) and the docs site (`speechwave-live/docs`).

## Problem Statement

The Chrome extension and the server agree on a set of strings and keys: the refusal reasons the server sends when a join or a push is refused, and the keys in the join reply that carry Extension settings and Extension tuning. This is a wire contract, and it is frozen at whatever the oldest installed extension understands.

Every Chrome extension release goes through Chrome Web Store review, so extension releases are rare and slow, while the server deploys at will. Two pending glossary alignment tickets show the cost. Renaming `capacity_reached` and `session_limit_reached` (server #26, extension #7) and renaming the overlay keys (server #10, extension #5) each need a coordinated release in which the extension must ship first and accept both names. Installed extensions can't be forced to update, so the server could not safely rename anything until the old extension had aged out. Without a general mechanism, every future wire change repeats this problem.

## Solution

The extension declares which **API version** it speaks when it connects. The server remembers it for the connection and speaks that version for every reply on it. A client that declares nothing is on version 1, which is exactly today's contract, so every installed extension keeps working unchanged.

Version 2 carries three pending renames: the refusal reasons for the Connection limit and the Monthly session limit, the join reply keys for the Reaction overlay size and its related tuning, and the Fireworks tuning keys (#44). The server translates in one place, so version 2 clients get the new names and version 1 clients get the old ones. Future wire changes become server work plus one extension release that opts into the new version.

A version that the server no longer supports is refused with an explicit reason, so old versions can be deprecated deliberately instead of breaking silently.

## Vocabulary

Domain terms are in `GLOSSARY.md`: **API version**, **Reaction overlay size**, **Connection limit**, **Monthly session limit**, **Extension settings**, **Extension tuning**, **Chrome extension**.

One working term is defined here and not in the glossary, because it names a field and not a domain concept:

- **Refusal reason** (field name `reason`): a short machine-readable string in the error reply to a refused join or push. It names why the server said no. The extension maps each string to a message for the Speaker.

## User Stories

1. As a Speaker with an old Chrome extension installed, I want my extension to keep working after the server changes its wire names, so that I don't have to update before my next Talk.
2. As a Speaker with an old extension who hits the Connection limit, I want to still see "Too many Speechwave connections on this account", so that the message makes sense.
3. As a Speaker with an old extension who hits the Monthly session limit, I want to still see "Monthly session limit reached", so that I know why my Session didn't start.
4. As a Speaker on the new extension, I want the same messages for both limits, so that nothing about the behaviour looks different to me.
5. As a Speaker who has just updated the extension, I want it to connect on the first try, so that I don't need to re-enter my API key or Talk.
6. As a Speaker who has just updated the extension, I want my Reaction overlay size to apply as soon as I'm connected, so that my slides look the way I set them.
7. As a Speaker whose extension is too old for the server, I want a clear message telling me to update it, so that I'm not left with a generic error.
8. As the maintainer, I want the extension to declare an API version when it joins, so that the server can answer in a format it understands.
9. As the maintainer, I want a client that declares no API version to be treated as version 1, so that every already-installed extension keeps working.
10. As the maintainer, I want an unsupported API version to be refused with an explicit refusal reason, so that deprecation is a deliberate act.
11. As the maintainer, I want the channel code to use one set of canonical names internally, so that the code follows the glossary and doesn't branch on version.
12. As the maintainer, I want all version translation in one module, so that adding a version or retiring one is a change in one place.
13. As the maintainer, I want a version to cover only the wire format and never behaviour, so that plan limits and session rules stay identical for every client.
14. As the maintainer, I want a test that every refusal reason has a version 1 translation, so that a future rename can't silently leave old clients without one.
15. As the maintainer, I want the same channel scenarios tested under each supported version, so that I know old and new clients get the right strings.
16. As the maintainer, I want an event whenever a client joins with its API version, so that I can see which versions are still in use.
17. As the maintainer, I want to log rejected joins with the version they declared, so that I can find clients that are being turned away.
18. As the maintainer, I want a stated rule for retiring a version, so that I don't have to decide ad hoc whether it is safe.
19. As the maintainer, I want renaming wire keys like the overlay keys not to need a coordinated release, so that glossary alignment work can proceed on the server's schedule.
20. As the maintainer, I want the extension's cached settings to be harmless after a version change, so that an upgrade never leaves the extension misconfigured.
21. As the maintainer, I want the extension to send its API version from a single constant, so that bumping it is a one-line change.
22. As a developer of the extension, I want a documented list of what each version contains, so that I know which names to use.
23. As a developer of the docs site, I want the explainer pages to use the current names and explain versions, so that readers aren't misled.
24. As the maintainer, I want the decision recorded as an ADR, so that a future reader knows why versions cover wire format only.
25. As the maintainer, I want the decisions log migrated to the ADR directory first, so that the new ADR is numbered after the existing ones.
26. As a future developer adding another channel or an HTTP endpoint for a client, I want the version concept to apply there without a rewrite, so that the contract stays one idea.

## Implementation Decisions

### The API version

- An API version is a positive integer that counts revisions of the client and server contract. It is independent of the Chrome extension's manifest version, which changes on every Chrome Web Store release, including releases that don't touch the contract.
- It is declared by the client as `api_version` in the channel join params, next to `api_key`. It is not a socket connect param: join params are available for every refusal reason in the join, and keep the change inside the reaction channel for now.
- A join with no `api_version` is version 1. Version 1 is today's contract, unchanged.
- A version covers the wire format only: event names, refusal reason strings, and the shape and key names of replies and payloads. It never changes behaviour (plan limits, what counts as a Full session, who can join). If a change in behaviour is needed, it uses a different mechanism, such as a new event or a flag.
- A join with an unsupported version (older than the oldest supported, or newer than the newest) is refused with the reason `unsupported_api_version`. The server doesn't guess the nearest version, because an extension that misreads replies fails in a harder-to-diagnose way.
- The concept is deliberately described as the contract between a client and Speechwave, not "the reaction channel protocol", so another channel or an HTTP endpoint can adopt it later. No shared negotiation framework is built now.

### Server structure

- The reaction channel uses the canonical (new) names internally: `connection_limit_reached` and `monthly_session_limit_reached`, plus the new join reply key names.
- A new module, `Speechwave.ApiVersion`, owns: the list of supported versions, the default version, validation of a declared version, and translation of outgoing wire values for a version. It knows nothing about channels.
- The channel reads `api_version` at join, validates it through the module, stores it in the socket assigns, and passes every outgoing refusal reason and the join reply through the module's translation.
- The module exposes the list of canonical refusal reasons, so a test can check that every one has a version 1 translation.
- Reasons that don't change between versions (`not_found`, `unauthorized`, `failed`) pass through unchanged.

### Contents of each version

Version 1 (today, the default):

- Refusal reasons: `capacity_reached` for the Connection limit and `session_limit_reached` for the Monthly session limit.
- Join reply `settings.overlay_size_percent`; join reply `tuning` keys `default_overlay_size_percent`, `min_overlay_size_percent`, `overlay_margin_px`.
- Fireworks join reply `tuning` keys `firework_font_size_ratio`, `firework_center_x_ratio`, `firework_center_y_ratio`, `firework_spread_min_ratio`, `firework_spread_range_ratio`.

Version 2:

- Refusal reasons: `connection_limit_reached` and `monthly_session_limit_reached`.
- Join reply `settings.reaction_overlay_size_percent`; join reply `tuning` keys `default_reaction_overlay_size_percent`, `min_reaction_overlay_size_percent`, `reaction_overlay_margin_px`.
- Fireworks join reply `tuning` keys `fireworks_font_size_ratio`, `fireworks_center_x_ratio`, `fireworks_center_y_ratio`, `fireworks_spread_min_ratio`, `fireworks_spread_range_ratio` (#44).
- Everything else is the same as version 1, including `fireworks_enabled`, the `emoji_*` tuning keys, the event names, and the `not_found`, `unauthorized` and `failed` reasons.

Version 2 is the union of these renames. An extension can't declare version 2 until it handles all of them, so the extension work is a single release.

### Naming

- `GLOSSARY.md` gains **API version**. The existing **Overlay size** term becomes **Reaction overlay size**, with the unqualified name under _Avoid_, because a Poll results overlay will need its own size. The settings page label follows the glossary.

### Deprecation

- On every successful join the server emits a telemetry event carrying the declared version. On a rejected join it writes a log line with the declared version. No new dashboard.
- A version is retired once its joins have been at or near zero for 30 days. Retiring means that joins on that version get `unsupported_api_version`.
- Cost, stated plainly: a version 1 extension has no message for `unsupported_api_version` and shows its generic error. This is the price of deprecating without an extension update, and it is why retirement waits for traffic to disappear.

### Extension

- The extension sends `api_version: 2` from a single constant in its connection code.
- The two refusal reason keys in the popup message maps are renamed (the old keys are dropped, because a version 2 client only receives the new names).
- A message is added for `unsupported_api_version`: "This version of the Speechwave extension is out of date. Update it in the Chrome Web Store."
- The four renamed config keys are used in the content script and in the extension's local default config. The duplication of defaults between the server and the extension is unchanged and remains accepted.
- The extension caches the last join reply in local storage. After an upgrade, a cache holding the old key names is ignored by the existing merge over defaults, and the first successful join replaces it. No migration code. The cost is that an upgraded extension shows the default Reaction overlay size until its next successful connection.

### Sequencing

1. The server ships first. Version 1 behaviour is unchanged and version 2 becomes available. Nothing breaks, because every installed extension is version 1.
2. The extension release that sends `api_version: 2` ships through Web Store review once the server is deployed.
3. The docs site updates after the extension release.

### Architecture decision record

- The decision "API versions cover the wire format only, are an integer in the join params, default to version 1, and unknown versions are refused" is an ADR: it's hard to reverse, surprising without context, and the result of a trade-off against the earlier "extension first, accept both names" approach. It is recorded as [ADR-0011](../adr/0011-api-versions-cover-the-wire-format-only.md).
- This repo records decisions in a single decisions log. The domain docs convention is one file per decision in an ADR directory. So the log is migrated first, one numbered file per entry in chronological order, and the new ADR is written as the next number after it.

## Testing Decisions

A good test here asserts what a client observes on the channel (join result, reply keys, refusal reasons) and not how the translation is implemented.

- **Main seam: the reaction channel, through a real join and push.** The prior art is the existing channel test file, which already exercises the Connection limit and the Monthly session limit through its join helper and reply assertions. The same scenarios run with no `api_version` (version 1), `api_version` 1, `api_version` 2 and an unknown version, asserting the exact refusal reason strings and the join reply keys. This also covers the default, the rejection of unsupported versions, and, with a telemetry handler, the join event.
- **Second seam: the version 1 mapping guard.** One test on `Speechwave.ApiVersion` asserts that every canonical refusal reason has a version 1 translation. The channel scenarios alone can't catch a missing mapping for a reason they don't trigger.
- **Extension: existing seams, no new ones.** The background script tests cover the join params (`api_version` is sent), the cached-config behaviour, and the handling of `unsupported_api_version`. The popup tests cover the message maps. The existing end-to-end suite against the dev server confirms that a version 2 extension works end to end with the server.
- Not tested directly: the 30-day retirement rule (it is a maintainer process) and the docs site pages.

## Out of Scope

- Internal renames from server #10 that don't cross the wire: the `users.overlay_size_percent` column, the `customize_overlay_size` virtual field, and the Data export key. They get their own server ticket, which blocks nothing. The column rename needs a migration that is safe during a rolling deploy, and the Data export key belongs to a versioned export format, so it needs its own `format_version` decision. Decision (issue #42): bump `format_version` from 2 to 3 for the renamed key. The column rename is done as expand then contract: the new column is added and backfilled, and the old column is dropped in a later release.
- The non-wire parts of extension #5 (the overlay element id, internal function names, README wording).
- Any version-aware behaviour. Versions never change what Speechwave does.
- Applying API versions to other channels or HTTP endpoints. No such client exists today.
- A dashboard for version usage, and automatic retirement of versions.
- Renaming the `presenters:<user id>` Presence topic (server #3). It is internal: the extension has no Presence code, so it isn't part of the contract.
- A glossary entry for "refusal reason".

## Further Notes

- Searched all server issues (#1 to #35) and all extension issues (#1 to #7), open and closed. Server #10 and extension #5 are the only other tickets with names that cross the wire. Server #26 and extension #7 are replaced by this work. Server #3, #11 and #22 don't cross the wire.
- Planned tickets (filed after this spec is reviewed, under a thin parent issue that links here):
  - Server: (1) migrate the decisions log to the ADR directory; (2) API version foundation, including the ADR, blocked by 1; (3) version 2 refusal reasons, absorbing #26, blocked by 2; (4) version 2 join reply keys and the Reaction overlay size glossary and label change, blocked by 2; (5) internal renames from #10, not versioned.
  - Extension: (6) declare API version 2 and adopt the new names, blocked by 3 and 4 being deployed. Closes #7 and shrinks #5.
  - Docs site: (7) update the four explainer pages that name the old strings and add an API version section to the websocket explainer, blocked by 6 being released.
- Existing tickets get comments: #26 and extension #7 are closed in favour of the new work; #10 and extension #5 are told that version-based translation removes their coordinated-release caveat.
