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
  hook.pushEvent("participant_key", {id: hook.participantKey})
}

const ParticipantKey = {
  mounted() {
    sendParticipantKey(this)
  },

  // A reconnect (network blip, server restart) starts a fresh LiveView
  // process, but LiveView keeps the existing hook and calls reconnected()
  // instead of mounted(). Send the id again so the new process recognises
  // the same person and picks up their place.
  reconnected() {
    sendParticipantKey(this)
  }
}

export default ParticipantKey
