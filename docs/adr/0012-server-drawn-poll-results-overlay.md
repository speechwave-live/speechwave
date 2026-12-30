# The server draws the Poll results overlay, and the Chrome extension shows it as an image

**Date:** 2026-12-30

**Decision:** The server draws the Poll results overlay as a self-contained SVG
and sends it to the Chrome extension with a position, as percentages of the
slide, and a text description. The extension shows it in an `<img>` and never
inserts the markup into the page. The extension still decides when the overlay
shows and keeps it aligned with the slide. It reports the slide's shape so the
server can draw to fit. The Reaction overlay, including the ✨ for a Vote, is
still drawn by the extension.

**Why:**
- We expect to give Speakers more choices later, such as chart types, colors,
  number formats and placement. Chrome Web Store review is slow and installed
  extensions can't be forced to update (see ADR-0011). Drawn on the server,
  these choices reach every extension that supports Polls as soon as they are
  deployed.
- An SVG in an `<img>` can't run scripts or load other files, so a mistake on
  the server can't run code in the Speaker's Google page.
- It adds no new way to fail. The totals come from the server in any case, and
  if nothing arrives, nothing is drawn.

**Alternatives considered:**
- Send the totals and let the extension draw. Rejected: every new option needs
  an extension release. This is the fallback if Google Slides ever blocks the
  image.
- Send HTML for the extension to insert. Rejected: it puts server markup in the
  Speaker's Google page, and the Chrome Web Store policy doesn't say whether
  it is allowed.

**Trade-offs:**
- The Chrome Web Store policy allows remote images that don't evaluate logic,
  but doesn't mention SVG by name. We are relying on SVG counting as an image.
- Only fonts installed on the Speaker's computer can be used.
- The extension can't make the results interactive.
- The way the image, position and description are sent is part of the wire
  format, so every supported API version has to keep it working.
- This differs from the Reaction overlay on purpose. Reactions are many small,
  fast animations, which suit drawing in the browser.
