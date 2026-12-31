# For Polls, the Chrome extension reports facts and the server decides

**Date:** 2026-12-30

**Decision:** The Chrome extension tells the server which slide is showing,
which Poll's title it matches (if any) and the slide's shape. The server
applies every rule about what that means: which slide is the Poll slide, which
is the Results slide, when a Poll opens and closes, and whether to show
results. The extension compares titles itself, so no slide text is sent to
Speechwave.

**Why:**
- Chrome Web Store review is slow and installed extensions can't be forced to
  update (see ADR-0011). Rules kept on the server can be corrected for everyone
  with a deploy.
- Two browsers can present the same Talk. With the rules in one place, they
  can't disagree about which slide is the Poll slide.
- The server already holds what the rules depend on: the Active session, the
  Votes and the remembered Poll slide.

**Alternatives considered:**
- Send the extension the remembered slide number and whether there are Votes,
  and let it apply the rules. Rejected: every correction needs an extension
  release, and older installs would keep the old rules.
- Send slide titles to the server and match them there. Rejected: it sends the
  text of the Speaker's slides to Speechwave.

**Trade-offs:**
- Title matching is the one rule left in the extension, so changing how
  forgiving it is needs an extension release. The server compares titles by the
  same rules to stop two Polls in a Talk sharing one, so the two copies must be
  kept in step.
- Nothing opens or appears until the server answers. If the connection is down,
  the slide is left untouched.
