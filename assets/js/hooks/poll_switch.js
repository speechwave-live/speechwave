// Someone about to tap an emoji shouldn't vote because a Poll opened under their
// finger, or the reverse.
const IGNORE_TAPS_MS = 600

const PollSwitch = {
  mounted() {
    this.ignoreTapsUntil = 0
    this.pollId = this.el.dataset.pollId
    // The page was first sent with the emoji, so an open Poll has just replaced them.
    if (this.pollId) this.ignoreTaps()

    // Capturing the click here stops it before LiveView or another hook sees it.
    this.el.addEventListener("click", e => {
      if (performance.now() >= this.ignoreTapsUntil) return
      if (!e.target.closest("#emoji-buttons, #poll-options")) return
      e.preventDefault()
      e.stopImmediatePropagation()
    }, true)

    this.el.addEventListener("focusin", e => this.focused = e.target)
    // A button that is disabled while it cools down loses focus, but the
    // Participant hasn't gone anywhere.
    this.el.addEventListener("focusout", e => {
      if (!e.target.disabled) this.focused = null
    })
  },

  // Removing an element can also send a focusout, so this is noted beforehand.
  beforeUpdate() {
    this.focusedBefore = this.focused
  },

  updated() {
    this.keepFocus()
    if (this.el.dataset.pollId === this.pollId) return
    this.pollId = this.el.dataset.pollId
    this.ignoreTaps()
  },

  // Without this, focus on something that disappears goes back to the top of the page.
  keepFocus() {
    if (!this.focusedBefore || this.focusedBefore.isConnected) return
    this.focused = null
    // Focus may have moved on while the button was disabled.
    if (document.activeElement && document.activeElement !== document.body) return
    const target = this.el.querySelector("#poll-title, #emoji-buttons")
    target?.focus({preventScroll: true})
  },

  ignoreTaps() {
    this.ignoreTapsUntil = performance.now() + IGNORE_TAPS_MS
  }
}

export default PollSwitch
