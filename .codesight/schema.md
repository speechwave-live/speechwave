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
