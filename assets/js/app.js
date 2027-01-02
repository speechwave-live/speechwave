// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//
// If you have dependencies that try to import CSS, esbuild will generate a separate `app.css` file.
// To load it, simply add a second `<link>` to your `root.html.heex` file.

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/speechwave"
import topbar from "../vendor/topbar"
import CopyToClipboard from "./hooks/copy_to_clipboard"
import EmojiButtons from "./hooks/emoji_buttons"
import EmojiStream from "./hooks/emoji_stream"
import ParticipantKey from "./hooks/participant_key"
import PollSwitch from "./hooks/poll_switch"

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: {...colocatedHooks, CopyToClipboard, EmojiButtons, EmojiStream, ParticipantKey, PollSwitch},
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#29d"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

// connect if there are any LiveViews on the page
liveSocket.connect()

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

// Home page demo animation — no-op on pages without #demo-reaction-overlay
document.addEventListener("DOMContentLoaded", () => {
  const overlay = document.getElementById("demo-reaction-overlay")
  if (!overlay) return

  const emojis = ["❤️", "😂", "👏", "🤯", "🎉", "😮"]
  const drifts = ["-8px", "5px", "-4px", "9px", "-6px", "7px"]
  let step = 0

  function spawnFloat(emoji, drift) {
    const el = document.createElement("div")
    el.className = "demo-float-emoji"
    el.textContent = emoji
    el.style.setProperty("--demo-drift", drift)
    const w = overlay.offsetWidth
    el.style.left = (8 + Math.random() * Math.max(0, w - 36)) + "px"
    overlay.appendChild(el)
    setTimeout(() => el.remove(), 2100)
  }

  function tick() {
    const i = step % emojis.length
    const btn = document.getElementById("demo-btn-" + i)
    if (btn) {
      btn.classList.add("tapping")
      setTimeout(() => btn.classList.remove("tapping"), 480)
    }
    setTimeout(() => spawnFloat(emojis[i], drifts[i]), 360)
    step++
    setTimeout(tick, 1800)
  }

  setTimeout(tick, 700)
})

// The lines below enable quality of life phoenix_live_reload
// development features:
//
//     1. stream server logs to the browser console
//     2. click on elements to jump to their definitions in your code editor
//
if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    // Enable server log streaming to client.
    // Disable with reloader.disableServerLogs()
    reloader.enableServerLogs()

    // Open configured PLUG_EDITOR at file:line of the clicked element's HEEx component
    //
    //   * click with "c" key pressed to open at caller location
    //   * click with "d" key pressed to open at function component definition location
    let keyDown
    window.addEventListener("keydown", e => keyDown = e.key)
    window.addEventListener("keyup", _e => keyDown = null)
    window.addEventListener("click", e => {
      if(keyDown === "c"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtCaller(e.target)
      } else if(keyDown === "d"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtDef(e.target)
      }
    }, true)

    window.liveReloader = reloader
  })
}

