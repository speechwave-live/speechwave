# Each Session keeps its own copy of a Poll

**Date:** 2026-12-30

**Decision:** When a Poll first opens in a Session, the Session makes its own
copy of the Poll's title, answers and option order. Votes and results use that
copy. While the Session is active, edits to the Poll also change its copy. Once
the Session ends, the copy never changes, even if the Poll is edited or deleted.
Each option keeps the same identity in the Poll and in every copy, and a Vote
belongs to the option, not to its letter.

**Why:**
- Results only make sense next to the question the Audience was asked. If past
  results used the Poll's current wording, rewording it would misreport them.
- A Speaker can change the wording or the order of the answers between Sessions
  and compare the results. An option can be followed from one Session to the
  next even if it moved from B to D.
- Speakers can edit Polls freely. Removing an option or deleting a Poll can't
  destroy results from past Sessions.
- A copy can't be added later for Sessions that have already ended, because
  what they showed would be lost.

**Alternatives considered:**
- Keep one Poll and show its current wording everywhere. Rejected: every edit
  rewrites past results, and removing an option deletes its past Votes.
- Lock a Poll after its first Vote. Rejected: one test Vote in rehearsal would
  stop the Speaker fixing a typo.
- Keep numbered versions of each Poll, with Sessions pointing to one. Rejected:
  it needs rules for when an edit makes a new version, and gives Speakers
  nothing that a copy doesn't.

**Trade-offs:**
- The same text is stored once per Session. Polls are small, so this costs
  little.
- An edit during an Active session has to update both the Poll and the copy.
- Edits during a Session leave no trace. If a Speaker rewords a Poll after some
  Votes are in, the results show only the final wording. Removing an option
  deletes its Votes in that Session, after a warning.
- Results can outlast their Poll, so Session analytics and the Data export must
  read the copy and not rely on the Poll still existing.
- A Poll belongs to one Talk, so nothing links Polls that ask the same question
  in different Talks.
