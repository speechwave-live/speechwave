# Speechwave

Speechwave lets a speaker's audience react with emoji during a talk, then shows the speaker what landed.

## Language

### Talks and sessions

**Talk**:
A named event a Speaker creates, with a permanent URL that all its Sessions share.
_Avoid_: Presentation (the slide deck in Google Slides, PowerPoint or Keynote, which Speechwave never stores)

**Speaker**:
The person giving a Talk, who owns it and starts its Sessions. "Presenter view" is Google Slides' own name for a screen mode and is not this term.
_Avoid_: Presenter, host, user

**Session**:
One live run of a Talk, from the moment the speaker starts it until it ends.
_Avoid_: TalkSession, live talk, run

**Active session**:
A Session that has started and has not yet ended or expired. A Talk has at most one.
_Avoid_: Open session

**Expired session**:
A Session that ended on its own because the Speaker never stopped it within 4 hours of starting.
_Avoid_: Stale session, abandoned session, session reaper

**Audience**:
Everyone listening to a Talk, whether or not they use Speechwave. Speechwave never counts the whole audience.
_Avoid_: Attendees, viewers, crowd

**Participant**:
A member of the Audience who has joined a Talk by opening its URL.
_Avoid_: Attendee, viewer, audience member

**Participant page**:
The page a Participant uses to take part in a Session, at the Talk's permanent URL.
_Avoid_: Reaction page, audience page, attendee page, talk page

**Place**:
The claim a Participant holds on a Talk while connected, counted against the plan's participant limit. It is kept for a short grace period after a disconnect so a dropped connection can pick it back up.
_Avoid_: Slot, seat

### Reactions

**Reaction**:
One emoji sent by a Participant during a Session. It is counted in the Session's analytics and shown live to the Speaker (through the Chrome extension) and to every Participant (on the Participant page).
_Avoid_: Tap, response, vote

**Cooldown**:
The short wait after a Participant sends a Reaction before they can send another. A Reaction sent during the Cooldown is ignored.
_Avoid_: Rate limit, rate limiting, throttle

**Reaction overlay**:
The layer of floating emoji the Chrome extension draws over the Speaker's slides, showing each Reaction as it arrives.
_Avoid_: Overlay (unqualified, since other overlays will follow), float overlay, emoji overlay, emoji stream

**Fireworks**:
A burst animation the Reaction overlay plays when the Audience converges on the same emoji. A Speaker can turn it off.
_Avoid_: Burst

### Analytics

**Session analytics**:
What a Speaker sees about one Session after the fact: reaction totals, how many Participants reacted, and a breakdown by slide. It has its own page for that Session.
_Avoid_: Analytics page, analytics dashboard, per-slide analytics (the slide breakdown is one part of it), stats

**Reacting participants**:
The number of distinct Participants who sent at least one Reaction in a Session. It counts people, not Reactions, and can be lower than the number of Participants who joined.
_Avoid_: Audience count, People reacting, reactors, unique users

**Reaction timeline**:
The part of Session analytics that shows how many Reactions arrived over the course of a Session, with the peak and each slide's first Reaction marked.
_Avoid_: Reactions over time, timeline chart, activity graph

**Admin stats**:
The internal page where the operator tracks Speechwave's own growth: users, signups, Talks and Sessions over the last 30 days. Speakers never see it.
_Avoid_: Stats (unqualified), dashboard, Speaker stats, session stats (use Session analytics)

**General reactions**:
Reactions that aren't tied to a slide, because the Speaker isn't presenting from a source that reports slide numbers. Session analytics groups them as General instead of under a slide.
_Avoid_: Slide 0, untracked reactions, general bucket

**Top emoji**:
The emoji sent most often in a Session, shown in Session analytics with how many times it was sent.
_Avoid_: Top reaction, most popular reaction, favorite emoji

**Session comparison**:
A side-by-side view in Session analytics of two Sessions of the same Talk, showing each one's Reactions slide by slide.
_Avoid_: Compare view, diff, versus view
