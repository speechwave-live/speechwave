# Glossary session prompt

A reusable prompt for populating `GLOSSARY.md` one cluster of terms per
session. Clear context between clusters; `GLOSSARY.md` is the only memory that
carries over. Fill in the two bracketed lines and paste everything below the
rule.

---

/grill-with-docs

I'm populating GLOSSARY.md for this brown-field repo, one cluster of terms per
session. I clear context between clusters, so GLOSSARY.md is the only memory
that carries over.

**This session's cluster:** Accounts and auth
**Terms to start from:** User, scope, identity, tokens, magic link, confirmation, suspicious user reaper, throttling

Before you ask me anything:

1. Read GLOSSARY.md (what's already settled), CLAUDE.md, and
   .codesight/wiki/index.md for orientation.
2. For each starting term, plus any related terms you find, search the code in
   lib/ (identifiers, types, UI strings) and docs/specs, docs/internal,
   GLOSSARY.md and CHANGELOG.md. For each term, report where it's used, in what
   sense, and what synonyms or competing words appear.
3. Present that as a short table of candidates and conflicts. A conflict is one
   word with several meanings, several words for one meaning, or code that
   disagrees with the docs or the glossary. Don't write anything to GLOSSARY.md
   yet.

Then grill me:

- One question at a time, with your recommended answer. Facts you can find in
  the repo are your job; only ask me for decisions.
- Be opinionated. Pick one canonical term and put the others under `_Avoid_`.
- Stay inside this cluster. If a term from another cluster comes up, note it
  and park it under "Parked for later" in your final summary.
- As each term is resolved, update GLOSSARY.md immediately, in the existing
  format. Keep definitions to one or two sentences, with no implementation
  details and no general programming terms.
- Don't change code or specs. Log any rename the code needs as a github issue
  under a "Glossary alignment" parent ticket, with the file locations. Don't fix
  it now.
- Also check the ../chrome-extension repo for rename the code needs and log as
  a github issue under a "Glossary alignment" parent ticket, with the file
  locations. Don't fix it now.
- Offer an ADR only if a decision is hard to reverse, surprising without
  context, and a real trade-off. Expect few or none.

When we're done, summarize: terms added or changed, conflicts resolved, renames
logged as "Glosssry alignment" tickets, and terms parked for later clusters.
Don't commit unless I ask. When I do ask, use a conventional commit such as
`docs: glossary for [cluster]`.

---

## Cluster progress

- [x] Talks and sessions: Talk, TalkSession, session reaper, presenter, audience, audience slots
- [x] Reactions: Reaction, batching, rate limiting, presence, the overlay
- [x] Analytics: Stats, Timeline, Chart, session analytics, CSV export
- [x] Accounts and auth: User, scope, identity, tokens, magic link, confirmation, suspicious user reaper, throttling
- [ ] Plans and pricing: plans, free tier, pricing, limits
- [ ] Data lifecycle: consent, data export, account deletion, deletion log, backups
- [ ] Chrome extension: overlay size, service worker, remote config, extension tuning (this is a separate repo, so only capture terms that cross the server boundary)

---

## Filing alignment tickets

"Part of #1" in an issue body is only text. GitHub's parent link is a separate
sub-issue relationship, and `gh issue create` cannot set it. After creating each
ticket (in either repo), link it to the parent, #1 in the server repo:

```sh
# <repo> is speechwave or chrome-extension; <n> is the new issue number
id=$(gh api repos/speechwave-live/<repo>/issues/<n> -q .id)
gh api -X POST repos/speechwave-live/speechwave/issues/1/sub_issues -F sub_issue_id=$id
```

It must be the issue's database id (`.id`), not its number. Check with
`gh api repos/speechwave-live/speechwave/issues/1 -q .sub_issues_summary`; the
`total` can lag a moment behind the child list. The extension repo's own parent
ticket (#4) is not a child of server #1.

## Carried forward

Parked by earlier clusters, for the cluster named:

- Plans and pricing: the plan on a User.
- Data lifecycle: consent, the typed-email check when deleting an account,
  `DataExportThrottle` (should follow Sign-in link cooldown naming), the data
  export format (its `sign_in_providers` key lists Identities).
- Chrome extension: overlay size and fireworks settings on a User.
- Unassigned: `welcomed_at` and the first-login welcome banner.
- Deliberately not in the glossary: Scope (a Phoenix convention, see CLAUDE.md).
