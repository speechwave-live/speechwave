# Chrome extension: overlay anchored to `.punch-present-iframe`, not the viewport/fullscreen assumption

**Date:** 2026-07-27

**Updated:** 2026-12-31. The overlay also anchors to the slide when there is no
presentation iframe. See "Update, 2026-12-31" at the end.

**Decision:** Position and stack the emoji-reaction overlay
(`chrome-extension/content/content.js`) relative to Google Slides' own
`.punch-present-iframe` element — the actual slide-rendering iframe —
instead of assuming the presentation always fills the browser viewport.

**Why:** The overlay was `position: fixed; bottom: 40px; right: 20px`, a
corner pinned to the browser viewport. That only ever looked "anchored to
the slide" by coincidence: in true OS-fullscreen Present mode the slide
iframe happens to fill the entire viewport, and a pre-existing
`fullscreenchange` listener re-parents the overlay into
`document.fullscreenElement` so it can compete for stacking within the
browser's fullscreen top layer. Neither condition holds in Google Slides'
"windowed" present mode (Presenter options → uncheck "Full screen" →
Slideshow, or exiting fullscreen via the browser's back button): no
`fullscreenchange` event ever fires there (the Fullscreen API is never
engaged), so the overlay stayed a plain sibling of `.punch-present-iframe`
in `document.body` — and that iframe carries its own z-index higher than
the overlay's, so the overlay rendered completely invisible underneath it,
not just misaligned.

Root cause was confirmed by direct instrumentation during a live debugging
session (chrome://extensions service-worker console + present-tab console):
`document.elementFromPoint()` at the overlay's own on-screen coordinates
returned the `.punch-present-iframe` element itself, proving the iframe was
painting on top despite the overlay's `z-index: 999999`.

A first pass anchored the overlay to `.punch-present-iframe`'s own
`getBoundingClientRect()` and fixed the invisibility, but live testing
surfaced a second, distinct problem: Google **letterboxes** the rendered
slide inside that iframe to preserve its aspect ratio (black bars above/
below or beside it depending on window shape), so the iframe's outer rect
is not the visible slide's rect — the overlay landed correctly stacked but
in the wrong spot (inside a letterbox bar, off the visible slide). Live
inspection of the iframe's contents found that
`.punch-viewer-svgpage-a11yelement[aria-label*="Slide"]` — the same element
`adapters/google_slides.js` already reads for slide-number tracking — is
sized and positioned to match the *visible* slide exactly (confirmed: its
rect and `.punch-viewer-svgpage-svgcontainer`'s rect were identical, and
the vertical offset matched the letterbox centering math precisely,
e.g. a 741×889 iframe letterboxing a 741×417 slide at y=236 —
`(889 - 417) / 2 = 236`). The fix reuses that element instead of inventing
new letterbox-math or a new selector.

**What changed:**
- `getPresentIframe()` locates `iframe.punch-present-iframe` if present.
- `getSlideRect()` reaches into that (same-origin) iframe's
  `contentDocument`, finds the `.punch-viewer-svgpage-a11yelement`, and
  returns its rect offset by the iframe's own rect — i.e. the visible
  slide's bounds in top-document coordinates, not the iframe's outer
  letterboxed bounds.
- `syncReactionOverlayPosition()` anchors the overlay's `left`/`top` to that rect's
  bottom-right corner (initially the same 20px/40px margins as the original
  viewport-corner design — the bottom margin was later halved to 20px, see
  part 3 below) and sets `z-index` to `2147483647` (max signed
  32-bit int) — a value no ordinary page content can outrank. Falls back to
  the iframe's own rect if the slide element isn't found inside it (e.g.
  present mode still loading), and falls back further to the original
  fixed-viewport-corner behavior when no presentation iframe exists at all
  (plain editor view, not presenting).
- `getOrCreateReactionOverlay()` re-syncs position on every call, which happens on
  both initial load and immediately before every emoji/fireworks spawn — so
  placement tracks iframe/slide resizing without a dedicated observer or
  timer.
- The existing `fullscreenchange`-based reparenting into
  `document.fullscreenElement` was **kept, not replaced** — see trade-offs.
- **Follow-up (same day, part 1):** live testing after the above found the
  overlay correctly positioned but not *scaled* — box size, margins, and
  emoji font size were all fixed pixel values, so a small/resized present
  window made emoji look oversized relative to the slide (and vice versa
  for a large window). Added `overlayScale = clamp(slideWidth /
  SLIDE_REFERENCE_WIDTH, MIN_OVERLAY_SCALE, MAX_OVERLAY_SCALE)` (reference
  width 960px, clamped to [0.4, 2]), computed in `syncReactionOverlayPosition()`
  from the resolved slide/iframe rect and applied to overlay
  width/height/margins in that same function, and to emoji/Fireworks font
  size and Fireworks center/spread in `spawnEmoji()`/`spawnFireworks()`.
- **Follow-up (same day, part 2 — tried and reverted):** first reaction to
  "the box sits higher than it used to" was to stop scaling the margin at
  all (treat it as fixed framing/padding, only scale the box and its
  contents). Live-tested and rejected: the user's actual design intent is
  that the overlay should cover roughly the *same proportion* of the slide
  at any size — a fixed-pixel margin works against that, since it shrinks
  as a fraction of the slide the bigger the slide gets. Reverted to scaling
  the margin proportionally like everything else.
- **Follow-up (same day, part 3):** the real issue with part 1 wasn't that
  the margin scaled — it's that the *base* bottom margin (40px, inherited
  unchanged from the original unscaled design) was simply too large once
  actually scaled up for a real, larger-than-960px slide. Halved
  `OVERLAY_BOTTOM_MARGIN` from 40 to 20; `OVERLAY_RIGHT_MARGIN` (20)
  unchanged. Both still scale proportionally with `overlayScale`.
  The 960px reference, the clamp bounds, and this halved margin are all
  still first guesses, not measured against real conference-room screen
  sizes — tune `SLIDE_REFERENCE_WIDTH`/`MIN_OVERLAY_SCALE`/
  `MAX_OVERLAY_SCALE`/`OVERLAY_BOTTOM_MARGIN` in `content.js` by eye if the
  proportions look off in practice.

**Trade-offs / things to know:**
- **Two overlay-placement mechanisms now coexist, deliberately.**
  `requestFullscreen()` promotes an element (and its subtree) into the
  browser's "top layer," which paints above *all* regular content — no
  z-index, however large, can beat it from outside that subtree.
  `document.querySelectorAll(':modal')` (matches anything currently in the
  top layer) returned empty during windowed-mode testing, confirming normal
  z-index rules apply there, which is why the max-z-index fix works for
  windowed mode. But if true OS-fullscreen mode promotes an element that
  *contains* `.punch-present-iframe` into that same top layer, the overlay
  would need to be physically reparented inside that subtree to compete at
  all, regardless of z-index — which is exactly what the pre-existing
  `fullscreenchange` listener already does. Both mechanisms were left in
  place rather than consolidated into one, since only the windowed case was
  reproduced and fixed this session; removing the fullscreen-specific path
  without live-verifying fullscreen mode against the new code would risk an
  unverified regression in the one mode already known to work. **Update:**
  live testing after shipping this fix confirmed emoji render correctly in
  *both* windowed and OS-fullscreen present mode, so the two-mechanism
  approach is verified, not just theorized.
- **`.punch-present-iframe` and `.punch-viewer-svgpage-a11yelement` are
  undocumented Google Slides implementation details** — the overlay-position
  fix now depends on the same selector `adapters/google_slides.js` already
  relied on for slide-number tracking, plus the iframe class name and the
  fact that the a11y element happens to be sized to match the visible
  slide. All of this is brittle to Google changing their DOM; no upstream
  contract. If `getSlideRect()` starts returning `null` (selector no longer
  matches), the code silently falls back to the iframe's own — possibly
  letterboxed — rect, so a future regression here would look like "overlay
  is visible but positioned wrong again," not a crash.
- **The root cause took an extended live-debugging session to isolate**
  because several red herrings looked causal along the way: an "Extension
  context invalidated" scare (ruled out — no such error ever appeared), a
  "message port closed before a response was received" error on every
  `chrome.tabs.sendMessage` call (still unexplained and apparently cosmetic
  — the content script's listener ran to completion with no thrown
  exception every time, so this never actually blocked functionality, but
  the sender-side error's own cause was never identified), and a
  window-focus/throttling theory (disproven — dispatching from an
  already-focused present-tab console failed identically to popup-clicking,
  before the real fix). The actual fix came from
  `document.elementFromPoint()` at the overlay's own coordinates, which
  named the covering element directly instead of requiring further
  inference.

## Update, 2026-12-31

The decision to anchor to the slide still holds, but the presentation iframe is
no longer the only way to find it. The text above describes the original fix.
These parts of it are out of date:

- **No presentation iframe doesn't mean the slide can't be found.** The overlay
  used to go straight to the window's corner. `syncReactionOverlayPosition()`
  now tries, in order:
  1. The slide label (`.punch-viewer-svgpage-a11yelement`) inside
     `iframe.punch-present-iframe`, or the iframe itself if the label is missing.
  2. With no such iframe, the slide label in the top document. Presenter view
     shows the slideshow in a separate `/present` tab that works this way
     (speechwave-live/chrome-extension#25).
  3. `#canvas-container`, which holds the slide in edit view.
  4. The window's corner, when none of these is found.
- **The slide label is found by class alone.** Google translates its
  `aria-label`, so looking for "Slide" there failed in most other languages
  (speechwave-live/chrome-extension#24).
- **The overlay's size is a percentage of the slide's**, set by the
  `reaction_overlay_size_percent` setting. This replaced `overlayScale` and its
  constants. The margin is now a fixed number of pixels
  (`reaction_overlay_margin_px`).

The extension repo's `docs/google_slides_dom_assumptions.md` lists what each
step assumes about Google Slides and when it was last checked by hand.
