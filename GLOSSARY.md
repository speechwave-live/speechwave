# Speechwave

Speechwave lets a speaker's audience react with emoji during a talk, then shows the speaker what landed.

## Language

### Talks and sessions

**Talk**:
A named event a Speaker creates, with a permanent Talk URL that all its Sessions share.
_Avoid_: Presentation (the slide deck in Google Slides, PowerPoint or Keynote, which Speechwave never stores)

**Talk URL**:
The permanent address of a Talk, which Participants open to reach its Participant page and which all its Sessions share.
_Avoid_: Audience URL, talk link, participant URL

**Talk slug**:
The short name at the end of a Talk URL. A Speaker enters it in the Chrome extension to connect to that Talk.
_Avoid_: Talk code, Talk ID, Slug (unqualified, until "Talk slug" has been said once on the same page)

**Speaker**:
The person giving a Talk, who owns it and starts its Sessions. "Presenter view" is Google Slides' own name for a screen mode and is not this term.
_Avoid_: Presenter, host. A Speaker is one role a User can have; use User when the role doesn't matter.

**Session**:
One live run of a Talk, from the moment the speaker starts it until it ends.
_Avoid_: TalkSession, live talk, run. Unqualified "session" never means a signed-in browser; say Browser session.

**Session label**:
The name a Session shows on the Dashboard and in Session analytics. It is "Session N" until the Speaker renames it.
_Avoid_: Session name, Session title

**Dashboard**:
The page where a Speaker creates and manages their Talks and Sessions.
_Avoid_: Home, My talks, Talks page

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
A member of the Audience who has joined a Talk by opening its Talk URL.
_Avoid_: Attendee, viewer, audience member

**Participant page**:
The page a Participant uses to take part in a Session, at the Talk URL.
_Avoid_: Reaction page, audience page, attendee page, talk page

**Place**:
The claim a Participant holds on a Talk while connected, counted against the Plan's Participant limit. It is kept for a short grace period after a disconnect so a dropped connection can pick it back up.
_Avoid_: Slot, seat

### Reactions

**Reaction**:
One emoji sent by a Participant during a Session. It is counted in the Session's analytics and shown live to the Speaker (through the Chrome extension) and to every Participant (on the Participant page).
_Avoid_: Tap (as a noun for the Reaction; tapping is just the gesture), response, vote

**Reaction cooldown**:
The short wait after a Participant sends a Reaction before they can send another. A Reaction sent during the Reaction cooldown is ignored.
_Avoid_: Cooldown (unqualified, since the Sign-in link cooldown also exists), rate limit, rate limiting, throttle

**Reaction overlay**:
The layer of floating emoji the Chrome extension draws over the Speaker's slides, showing each Reaction as it arrives.
_Avoid_: Overlay (unqualified, since other overlays will follow), float overlay, emoji overlay, emoji stream

**Fireworks**:
A burst animation the Reaction overlay plays when the Audience converges on the same emoji. A Speaker can turn it off.
_Avoid_: Burst, Fireworks mode, Fireworks animations, Firework (singular)

### Polls

**Poll**:
A question with lettered options that a Speaker attaches to a Talk, so its Participants can each pick one. It is set up once and can be used in every Session of that Talk.
_Avoid_: Question, survey, quiz (which implies a correct answer)

**Vote**:
One Participant's chosen option in a Poll during a Session.
_Avoid_: Response, answer, submission, Reaction (a Vote is never counted as one)

**Poll slide**:
The slide in the Speaker's presentation that shows a Poll's question and options. The Poll's title, written on the slide, is what ties the two together. A Poll has one Poll slide in a Session, even if other slides carry the same title.
_Avoid_: Question slide, voting slide

**Results slide**:
The slide a Speaker places after a Poll slide and leaves mostly empty, so the Poll results overlay has room.
_Avoid_: Answer slide, chart slide

**Poll results overlay**:
The layer the Chrome extension draws over a Results slide to show how the Votes in a Poll were split.
_Avoid_: Overlay (unqualified), results chart, poll overlay

### Analytics

**Session analytics**:
What a Speaker sees about one Session after the fact: reaction totals, how many Participants reacted or voted, the results of each Poll, and a breakdown by slide. It has its own page for that Session.
_Avoid_: Analytics page, analytics dashboard, per-slide analytics (the slide breakdown is one part of it), stats

**Reacting participants**:
The number of distinct Participants who sent at least one Reaction in a Session. It counts people, not Reactions, and can be lower than the number of Participants who joined.
_Avoid_: Audience count, People reacting, reactors, unique users

**Voting participants**:
The number of distinct Participants who cast at least one Vote in a Session. It counts people, not Votes, and is separate from Reacting participants: someone who did both is counted in each.
_Avoid_: Voters, turnout (Speechwave doesn't know how many Participants could have voted), respondents

**Reaction timeline**:
The part of Session analytics that shows how many Reactions arrived over the course of a Session, with the peak, each slide's first Reaction and each Poll's first opening marked. Votes are not drawn on it.
_Avoid_: Engagement timeline, Reactions over time, timeline chart, activity graph

**Admin stats**:
The internal page where an Admin tracks Speechwave's own growth: users, signups, Talks and Sessions over the last 30 days. Speakers never see it.
_Avoid_: Stats (unqualified), dashboard, Speaker stats, session stats (use Session analytics)

**General reactions**:
Reactions that aren't tied to a slide, because no slide number was available when they were sent: the Speaker hadn't started presenting yet, or is presenting from a source that doesn't report slide numbers. Session analytics groups them as General instead of under a slide.
_Avoid_: Slide 0, untracked reactions, general bucket

**Top emoji**:
The emoji sent most often in a Session, shown in Session analytics with how many times it was sent.
_Avoid_: Top reaction, most popular reaction, favorite emoji

**Top slide**:
The slide that got the most Reactions in a Session, shown in Session analytics.
_Avoid_: Best slide, hottest slide

**Session comparison**:
A side-by-side view in Session analytics of two Sessions of the same Talk, showing each one's Poll results and its Reactions slide by slide. The earlier Session always comes first.
_Avoid_: Compare view, diff, versus view

### Accounts and auth

**User**:
Anyone with a sign-in record, whatever their role (Speaker, admin, or others to come). The interface calls a User's record their "account".
_Avoid_: Member, customer

**Sign in**:
To get into a User's account, by clicking a Sign-in link or by using a linked sign-in provider. There is no separate sign-up step: signing in for the first time creates the User.
_Avoid_: Log in, login, sign up, register

**Sign-in link**:
The link Speechwave emails to an address so its owner can sign in without a password. It works once and expires after 15 minutes.
_Avoid_: Magic link, login link, log-in link

**Browser session**:
The time a browser stays signed in to a User's account after they sign in, up to 14 days. It has nothing to do with a Talk's Sessions.
_Avoid_: User session, session token, login session

**Identity provider**:
A third party a User can sign in with instead of a Sign-in link: Google, Microsoft or GitHub.
_Avoid_: Sign-in provider, OAuth provider, social login

**Identity**:
One User's link to an Identity provider, so they can sign in with it. A User can have several, and an Identity is always that one User's, never shared.
_Avoid_: Linked account, OAuth account, sign-in provider (the provider is the third party, not the User's link to it)

**Confirmed user**:
A User who has completed a sign-in at least once, which proves they own their email address. No separate confirmation email is ever sent.
_Avoid_: Verified user, activated user, registered user

**Unconfirmed user**:
A User who has never completed a sign-in, for example because they never opened their Sign-in link.
_Avoid_: Unverified user, inactive user

**Onboarding user**:
An Unconfirmed user whose account is under 3 days old, still with a fair chance of opening their Sign-in link.
_Avoid_: New user, pending user

**Suspicious user**:
An Unconfirmed user, other than an admin, whose account is at least 3 days old. Speechwave deletes them automatically once the account is 15 days old, since they never signed in and hold no data.
_Avoid_: Junk user, bot user, abandoned user, suspicious user reaper

**Sign-in link cooldown**:
The wait Speechwave requires before sending another Sign-in link: 60 seconds for the same email address, and for the same network address a wait that starts at 30 seconds and doubles after each early retry, up to 30 minutes. A request made during the wait gets no link.
_Avoid_: Cooldown (unqualified), throttle, auth throttle, rate limit

**API key**:
The secret a Speaker pastes into the Chrome extension so it can connect as their User. Regenerating it disconnects the extension until the new key is pasted.
_Avoid_: Token, access token, extension key

**Admin**:
A User who runs Speechwave itself rather than giving Talks. An Admin can open Admin stats, and their account can't be deleted from Settings, so the site always keeps one. The same person can also be a Speaker.
_Avoid_: Operator, super admin, administrator

**Welcome banner**:
A one-time message under the header that greets a new User and points them to the Getting Started guide. It stays until they dismiss it, then never returns.
_Avoid_: Welcome message, First-login banner, Onboarding banner, Welcome flash

### Plans and pricing

**Plan**:
What a User's account is entitled to: how many people can be connected to their Talks at once, how many full Sessions they can run each month, and how many Polls each Talk can have. Every User is on exactly one Plan.
_Avoid_: Tier, free tier, subscription, package

**Free plan**:
The Plan every User starts on, at no cost and with no time limit. It has a Participant limit, a Monthly session limit and a Poll limit.
_Avoid_: Free tier, Basic

**Pro plan**:
A Paid plan with no Participant limit, no Monthly session limit and no Poll limit.
_Avoid_: Premium, Pro tier

**Enterprise plan**:
A Paid plan for teams and conferences, with everything in the Pro plan.
_Avoid_: Org, Organization plan, Org plan

**Paid plan**:
Any Plan other than the Free plan: the Pro plan or the Enterprise plan.
_Avoid_: Premium plan, upgraded plan

**Participant limit**:
The most Participants a Plan allows to be connected to one Talk at once. A Participant who arrives when every Place is taken is turned away.
_Avoid_: Participant cap, max participants, audience limit, capacity, seat limit

**Full session**:
A Session that lasted longer than 10 minutes. Only Full sessions count toward a Plan's Monthly session limit, so a quick test run is free.
_Avoid_: Complete session, long session, billable session

**Monthly session limit**:
The most Full sessions a Plan allows a User to start in a calendar month, resetting on the 1st. Once it is reached, the User can't start another until the next month.
_Avoid_: Session limit (unqualified), monthly limit, session quota, session cap

**Poll limit**:
The most Polls a Plan allows a Talk to have set up at once. Deleting a Poll makes room for another, even if past Sessions keep its results.
_Avoid_: Poll cap, Poll quota, max Polls

**Connection limit**:
The most Chrome extensions a User can have connected at once, across all their Talks. It is the same on every Plan and exists to stop one account being shared between people.
_Avoid_: Capacity, account-sharing limit, presenter limit, extension limit

### Data lifecycle

**Marketing consent**:
A User's opt-in permission to be emailed about new features and announcements, given when they sign in or ask to be notified about a Plan. A User can withdraw it from Settings, and the record of it is kept either way.
_Avoid_: Email consent, Notification consent, Opt-in, Newsletter subscription

**Consent export**:
A CSV an Admin downloads of the Users who currently have Marketing consent, filtered by where and when they gave it.
_Avoid_: Email consent export, Mailing list export

**Data export**:
The zip a User downloads from Settings with a copy of the personal data Speechwave holds about them. The button reads "Download my data" because a button names an action; the zip it produces is the Data export.
_Avoid_: GDPR export, Data download, Takeout

**Account deletion**:
The permanent, immediate removal of a User and everything under them: their Talks, Polls, Sessions, Reactions and Votes. The Settings button reads "Delete account".
_Avoid_: Account removal, Erasure, Reaping

**Self-deletion**:
Account deletion that a User starts themselves from Settings, after typing their email address to confirm. An Admin cannot do it.
_Avoid_: Self-service deletion, Account closure

**Deletion log**:
The record of which accounts have been deleted and why, kept so a Restore can't bring a deleted User back. It holds no email address or other personal details, and after 30 days it forgets which account each entry was, keeping only the date and reason for reporting.
_Avoid_: Deletions DB, Tombstone list, Blocklist, Deleted-users table

**Backup**:
Any saved copy of Speechwave's data that could be put back after a failure, including the host's own volume snapshots. Deleted data leaves every Backup within 30 days.
_Avoid_: Dump, Copy

**Restore**:
Putting a Backup back in place of the live data. It brings deleted Users back unless the Deletion log is applied afterwards.
_Avoid_: Rollback (which means reverting a database change), Recovery

**Data export cooldown**:
The five-minute wait before a User can download another Data export. A request made during the wait gets no zip.
_Avoid_: Throttle, Export rate limit, Download limit

### Chrome extension

**Chrome extension**:
The add-on a Speaker installs in Chrome. It connects to a Talk with their API key and draws the Reaction overlay over their Google Slides.
_Avoid_: Browser extension, Speechwave extension, Extension (unqualified, except inside the Chrome extension's own popup, store listing and README, where it is the only extension in view, or once "Chrome extension" has been said on the same page)

**API version**:
The revision of the contract between a client and Speechwave that the client declares when it connects. A client that declares none is on the first version. It changes only what is said on the wire, never what Speechwave does.
_Avoid_: Extension version (that is the Chrome Web Store release), protocol version, wire version

**Extension settings**:
A User's saved choices about how the Chrome extension looks: the Reaction overlay size and whether Fireworks play. They apply the next time the extension connects.
_Avoid_: Overlay settings, Presentation overlay, Extension options, Preferences

**Reaction overlay size**:
How much of the slide the Reaction overlay covers, as a percentage. A User who hasn't chosen one gets Speechwave's default.
_Avoid_: Overlay size (unqualified, since the Poll results overlay will have its own), Overlay scale, Overlay percent, Slide coverage

**Extension tuning**:
Speechwave-wide values that control how the Reaction overlay animates, the same for every User and not changeable by them. Speechwave can change them without a new release of the Chrome extension. Extension settings are the per-User counterpart.
_Avoid_: Tuning constants, Animation config, Global settings
