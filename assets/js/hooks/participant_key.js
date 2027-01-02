import {participantKey} from "../participant_key"

// Tell the server who this is. On a free-plan talk this is also what claims
// the visitor's place, so the server sends no reactions until it arrives.
//
// This hook sits on an element that is always on the Participant page. The
// emoji buttons are not: an open Poll takes their place.
//
// The id is looked up once and kept on the hook. When localStorage is
// blocked, participantKey() makes up a new random id on every call, so asking
// again on a reconnect would claim a second place while the first is still
// held for its grace period. On a full talk that person would be turned away.
function sendParticipantKey(hook) {
  hook.participantKey ??= participantKey(hook.el.dataset.talkSlug)
  const params = {id: hook.participantKey}
  if (hook.shownPoll) params.shown_poll = hook.shownPoll
  if (hook.unsavedVote) params.unsaved_vote = hook.unsavedVote
  hook.pushEvent("participant_key", params)
    // Kept until the server has it, in case the connection drops again first.
    .then(() => {
      if (hook.unsavedVote === params.unsaved_vote) hook.unsavedVote = null
    })
    .catch(() => {})
}

// Putting the text in again makes a screen reader say it each time, not only the
// first.
function sayVoteFailed(hook) {
  const message = hook.el.querySelector("#vote-failed")
  if (!message) return
  message.removeAttribute("hidden")
  message.textContent = message.textContent
}

const isChosen = option => option.getAttribute("aria-pressed") === "true"

// Without a connection the server can't say that a Vote wasn't saved, so the
// page says so itself. The option goes with the id after the reconnect, because
// the Vote may have been saved with only the answer lost.
function voteFailed(hook) {
  hook.unsavedVote = hook.tappedOption
  sayVoteFailed(hook)
}

const ParticipantKey = {
  mounted() {
    sendParticipantKey(this)
    this.handleEvent("vote_failed", () => sayVoteFailed(this))

    this.el.addEventListener("click", e => {
      const option = e.target.closest("#poll-options button")
      if (!option) return
      // Tapping the chosen option again does nothing, so nothing can fail.
      if (this.offline && isChosen(option)) return
      this.tappedOption = option.getAttribute("phx-value-option-id")
      // LiveView drops taps made while there is no connection.
      if (this.offline) voteFailed(this)
    })
  },

  // Called again each time an attempt to reconnect fails.
  disconnected() {
    this.offline = true
    // After a reconnect the server starts afresh and would announce this Poll again.
    this.shownPoll = this.el.querySelector("#poll-switch").dataset.pollId
    const waiting = [...this.el.querySelectorAll("#poll-options .phx-click-loading")]
    waiting.forEach(option => option.classList.remove("phx-click-loading"))
    if (waiting.some(option => !isChosen(option))) voteFailed(this)
  },

  // A reconnect (network blip, server restart) starts a fresh LiveView
  // process, but LiveView keeps the existing hook and calls reconnected()
  // instead of mounted(). Send the id again so the new process recognises
  // the same person and picks up their place.
  reconnected() {
    this.offline = false
    sendParticipantKey(this)
  }
}

export default ParticipantKey
