# Database

> **Navigation aid.** Schema shapes and field types extracted via AST. Read the actual schema source files before writing migrations or query logic.

**ecto** — 12 models

### User

- `email`: string
- `authenticated_at`: timestamp
- `api_key`: string
- `plan`: enum
- `is_admin`: boolean
- `confirmed_at`: timestamp
- `welcomed_at`: timestamp
- `reaction_overlay_size_percent`: integer
- `fireworks_enabled`: boolean
- `customize_reaction_overlay_size`: boolean
- _relations_: identities: has_many(Speechwave.Accounts.UserIdentity)

### UserConsent

fk: user_id

- `consent_type`: string
- `granted`: boolean
- `granted_at`: timestamp
- `source`: string
- `revoked_at`: timestamp
- `user_id`: integer _(fk)_
- _relations_: user: belongs_to(User)

### UserIdentity

fk: user_id

- `provider`: string
- `uid`: string
- `user_id`: integer _(fk)_
- _relations_: user: belongs_to(Speechwave.Accounts.User)

### UserToken

fk: user_id

- `token`: bytes
- `context`: string
- `sent_to`: string
- `authenticated_at`: timestamp
- `user_id`: integer _(fk)_
- _relations_: user: belongs_to(Speechwave.Accounts.User)

### Poll

fk: talk_id

- `title`: string
- `title_key`: string
- `talk_id`: integer _(fk)_
- _relations_: talk: belongs_to(Speechwave.Talks.Talk), options: has_many(PollOption)

### PollOption

fk: poll_id

- `position`: integer
- `text`: string
- `poll_id`: integer _(fk)_
- _relations_: poll: belongs_to(Speechwave.Polls.Poll)

### SessionPoll

fk: poll_id, talk_session_id

- `poll_id`: integer _(fk)_
- `title`: string
- `slide_number`: integer
- `opened_at`: timestamp
- `talk_session_id`: integer _(fk)_
- _relations_: talk_session: belongs_to(Speechwave.Talks.Session), options: has_many(SessionPollOption)

### SessionPollOption

fk: poll_option_id, session_poll_id

- `poll_option_id`: integer _(fk)_
- `position`: integer
- `text`: string
- `session_poll_id`: integer _(fk)_
- _relations_: session_poll: belongs_to(Speechwave.Polls.SessionPoll)

### Vote

fk: session_poll_id, session_poll_option_id

- `participant_key`: string
- `session_poll_id`: integer _(fk)_
- `session_poll_option_id`: integer _(fk)_
- _relations_: session_poll: belongs_to(Speechwave.Polls.SessionPoll), session_poll_option: belongs_to(Speechwave.Polls.SessionPollOption)

### Reaction

fk: talk_session_id

- `emoji`: string
- `slide_number`: integer
- `participant_key`: string
- `talk_session_id`: integer _(fk)_
- _relations_: talk_session: belongs_to(Speechwave.Talks.Session)

### Session

fk: talk_id

- `label`: string
- `started_at`: timestamp
- `ended_at`: timestamp
- `participant_limit_hit_at`: timestamp
- `talk_id`: integer _(fk)_
- _relations_: talk: belongs_to(Speechwave.Talks.Talk), reactions: has_many(Speechwave.Reactions.Reaction)

### Talk

fk: user_id

- `title`: string
- `slug`: string
- `user_id`: integer _(fk)_
- _relations_: user: belongs_to(Speechwave.Accounts.User), talk_sessions: has_many(Speechwave.Talks.Session)

## Schema Source Files

Search for ORM schema declarations:
- Drizzle: `pgTable` / `mysqlTable` / `sqliteTable`
- Prisma: `prisma/schema.prisma`
- TypeORM: `@Entity()` decorator
- SQLAlchemy: class inheriting `Base`

---
_Back to [overview.md](./overview.md)_