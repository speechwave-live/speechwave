# API versions cover the wire format only

**Date:** 2026-12-07

**Decision:** The Chrome extension declares its **API version** as a positive integer,
`api_version`, in the channel join params. A join with no `api_version` is
version 1, which is the contract that every installed extension already speaks.
A version covers only what is said on the wire: event names, refusal reason
strings, and the shape and key names of replies and payloads. It never changes
what Speechwave does, so plan limits, what counts as a Full session and who
can join are the same for every client. A join with a version the server does
not support, older or newer, is refused with the reason
`unsupported_api_version`. The server does not guess the nearest version.

**Why:**
- Chrome Web Store review makes extension releases slow and rare, and installed
  extensions cannot be forced to update. The server deploys at will. Without
  versions, the wire names stay frozen at whatever the oldest installed
  extension understands, and glossary renames that cross the wire (the
  Connection limit and Monthly session limit refusal reasons, the Reaction
  overlay size keys) each need their own coordinated release.
- Keeping behaviour out of a version means the channel code has one set of
  rules and one set of canonical names. Translation to a version's wire format
  happens in one module on the way out. If a change in behaviour is ever
  needed, it uses a different mechanism, such as a new event or a flag.
- An extension that misreads a reply fails in a way that is harder to diagnose
  than an explicit refusal, so an unknown version is refused and not guessed.

**Alternatives considered:**
- Chrome extension first, accepting both names. The extension ships a release that
  understands the old and new name, and the server renames only after the old
  extension has aged out. Rejected: it has to be repeated for every wire
  change, the server cannot rename anything until old installs disappear, and
  there is no way to see when that has happened.
- Declaring the version as a socket connect param. Rejected: join params are
  available for every refusal reason in a join, and this keeps the change
  inside the reaction channel.
- Using the extension's manifest version. Rejected: it changes on every Web
  Store release, including releases that do not touch the contract.

**Trade-offs:**
- Retiring a version has a cost that cannot be avoided. A version 1 extension
  has no message for `unsupported_api_version` and shows its generic error.
  This is the price of deprecating without an extension update, so a version
  is retired once its joins have been at or near zero for 30 days.
- Every supported version is code to keep correct. The translation lives in
  `Speechwave.ApiVersion`, with a test that every canonical refusal reason has
  a version 1 translation, so a rename cannot silently leave old clients
  without one.

Spec: `docs/specs/2026-12-06-api-versioning-design.md`.
