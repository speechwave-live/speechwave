defmodule SpeechwaveWeb.TalkLiveVotingPrototype do
  @moduledoc """
  PROTOTYPE, throwaway. Never merge to main.

  Question (issue #56): how should the Participant page look and behave as a
  Poll opens, is voted in, and closes?

  Three variants on the existing `/t/:slug` page, switchable via `?variant=`:

    * A - letters swap in where the emoji were
    * B - the question and full answers replace the page
    * C - a big letter pad slides up over the page
    * D - the outcome of round one: B's rows if the Speaker typed the answers,
      A's tiles if not, with the question always shown

  Votes and Reactions are stubs held in LiveView memory. Nothing is saved.
  """
  use SpeechwaveWeb, :html

  import Phoenix.LiveView, only: [push_event: 3, push_patch: 2]

  @variants [
    {"A", "Swap in place"},
    {"B", "Question and answers"},
    {"C", "Letter pad"},
    {"D", "Combined"}
  ]
  @keys Enum.map(@variants, &elem(&1, 0))
  @question "Which database do you reach for first?"
  @options [
    "PostgreSQL",
    "SQLite",
    "MySQL or MariaDB",
    "Whatever the cloud provider's managed service happens to be this year",
    "MongoDB",
    "Redis",
    "A spreadsheet",
    "I avoid databases"
  ]
  @crowd_ms 350

  # -- state ---------------------------------------------------------------

  def apply_params(%{"variant" => v}, socket) when v in @keys do
    if socket.assigns[:proto] do
      put(socket, variant: v)
    else
      if Phoenix.LiveView.connected?(socket),
        do: Process.send_after(self(), {:proto, :crowd}, @crowd_ms)

      assign(socket, :proto, %{
        variant: v,
        open: false,
        round: 0,
        count: 4,
        vote: nil,
        pending: nil,
        closed_notice: false,
        guard: true,
        slow: false,
        sparkles: true,
        answers: true,
        crowd: true,
        said: ""
      })
    end
  end

  def apply_params(_params, socket), do: assign(socket, :proto, nil)

  def event("variant", %{"to" => to}, socket) when to in ["prev", "next"] do
    step = if to == "next", do: 1, else: -1
    i = Enum.find_index(@keys, &(&1 == socket.assigns.proto.variant))
    v = Enum.at(@keys, rem(i + step + length(@keys), length(@keys)))
    push_patch(socket, to: ~p"/t/#{socket.assigns.talk.slug}?variant=#{v}")
  end

  def event("open", _, socket), do: open(socket)

  def event("open_soon", _, socket) do
    Process.send_after(self(), {:proto, :open}, 3000)
    socket
  end

  def event("close", _, socket), do: close(socket)

  def event("reset", _, socket),
    do: put(socket, open: false, vote: nil, pending: nil, closed_notice: false, said: "")

  def event("count", %{"by" => by}, socket) do
    count = (socket.assigns.proto.count + String.to_integer(by)) |> max(2) |> min(8)
    put(socket, count: count, vote: nil)
  end

  def event("toggle", %{"key" => key}, socket) do
    key = Enum.find([:guard, :slow, :sparkles, :crowd, :answers], &(to_string(&1) == key))
    put(socket, [{key, !socket.assigns.proto[key]}])
  end

  def event("react", %{"emoji" => emoji}, socket) do
    if socket.assigns.proto.open,
      do: socket,
      else: socket |> float_phone([emoji]) |> float_slide([emoji])
  end

  def event("vote", %{"letter" => letter}, socket) do
    p = socket.assigns.proto

    if p.open and letter != p.vote do
      Process.send_after(self(), {:proto, {:accept, letter}}, if(p.slow, do: 1500, else: 80))
      put(socket, pending: letter)
    else
      socket
    end
  end

  def info(:open, socket), do: open(socket)

  def info({:accept, letter}, socket) do
    p = socket.assigns.proto

    cond do
      # A Vote that arrives after the Poll closes is ignored.
      not p.open ->
        put(socket, pending: nil)

      p.vote == nil ->
        socket
        |> put(vote: letter, pending: nil, said: "You voted #{letter}.")
        |> sparkle()

      true ->
        put(socket, vote: letter, pending: nil, said: "Vote changed to #{letter}.")
    end
  end

  def info({:clear_notice, round}, socket) do
    if socket.assigns.proto.round == round, do: put(socket, closed_notice: false), else: socket
  end

  def info(:crowd, socket) do
    Process.send_after(self(), {:proto, :crowd}, @crowd_ms)
    p = socket.assigns.proto

    cond do
      not p.crowd ->
        socket

      p.open ->
        sparkle(socket)

      true ->
        Enum.random(["❤️", "😂", "👏", "🔥"])
        |> then(&(socket |> float_phone([&1]) |> float_slide([&1])))
    end
  end

  defp open(socket) do
    p = socket.assigns.proto

    said =
      "Poll open: #{@question} Choose from A to #{last_letter(p.count)}." <>
        if(p.vote, do: " You voted #{p.vote}.", else: "")

    put(socket, open: true, round: p.round + 1, closed_notice: false, said: said)
  end

  defp close(%{assigns: %{proto: %{open: false}}} = socket), do: socket

  defp close(socket) do
    p = socket.assigns.proto
    Process.send_after(self(), {:proto, {:clear_notice, p.round}}, 6000)

    voted = if p.vote, do: " You voted #{p.vote}.", else: ""

    put(socket,
      open: false,
      pending: nil,
      closed_notice: true,
      said: "Poll closed.#{voted} Emoji reactions are back."
    )
  end

  defp sparkle(socket) do
    socket = float_slide(socket, ["✨"])
    p = socket.assigns.proto
    phone? = if p.variant == "D", do: not p.answers, else: p.sparkles
    if phone?, do: float_phone(socket, ["✨"]), else: socket
  end

  defp float_phone(socket, emojis), do: push_event(socket, "reactions_batch", %{emojis: emojis})
  defp float_slide(socket, emojis), do: push_event(socket, "proto_slide_float", %{emojis: emojis})
  defp put(socket, kv), do: assign(socket, :proto, Map.merge(socket.assigns.proto, Map.new(kv)))

  defp last_letter(count), do: <<?A + count - 1>>

  defp options(count) do
    @options |> Enum.take(count) |> Enum.with_index(fn text, i -> {<<?A + i>>, text} end)
  end

  # -- page ----------------------------------------------------------------

  attr :proto, :map, required: true
  attr :talk, :map, required: true
  attr :emojis, :list, required: true

  def page(assigns) do
    assigns = assign(assigns, options: options(assigns.proto.count), question: @question)

    ~H"""
    <style>
      @keyframes proto-arm {
        0%, 99% { pointer-events: none; }
        0% { opacity: 0.25; }
        100% { opacity: 1; pointer-events: auto; }
      }
      .proto-guard { animation: proto-arm 600ms ease-out; }
      @keyframes proto-sheet { from { transform: translateY(100%); } to { transform: none; } }
      .proto-sheet { animation: proto-sheet 280ms ease-out; }
      @media (prefers-reduced-motion: reduce) { .proto-sheet { animation: none; } }
    </style>

    <div class="mx-auto max-w-6xl pb-56 lg:grid lg:grid-cols-[1fr_390px] lg:gap-10 lg:p-8 lg:pb-56">
      <.slide question={@question} options={@options} open={@proto.open} />

      <div class="relative flex min-h-[640px] flex-col overflow-hidden bg-canvas lg:rounded-xl lg:border lg:border-hairline">
        <p id="proto-status" role="status" class="sr-only">{@proto.said}</p>
        <.variant_a :if={@proto.variant == "A"} {assigns} />
        <.variant_b :if={@proto.variant == "B"} {assigns} />
        <.variant_c :if={@proto.variant == "C"} {assigns} />
        <.variant_d :if={@proto.variant == "D"} {assigns} />
      </div>
    </div>

    <.controls proto={@proto} />
    """
  end

  # A: nothing moves. Letter tiles take the emoji buttons' exact spot.
  defp variant_a(assigns) do
    ~H"""
    <div class="p-6">
      <h1 class="mb-2 text-2xl font-bold">{@talk.title}</h1>
      <p class="mb-6 text-steel">
        {if @proto.open,
          do: "Poll open! Tap the letter of your answer on the slide",
          else: "React live! Your emoji appears on the speaker's screen"}
      </p>
      <.stream id="stream-a" />
      <div
        :if={@proto.open}
        id={"letters-a-#{@proto.round}"}
        role="group"
        aria-label={@question}
        class={["flex flex-wrap gap-3", @proto.guard && "proto-guard"]}
      >
        <button
          :for={{letter, text} <- @options}
          phx-click="proto:vote"
          phx-value-letter={letter}
          aria-pressed={to_string(@proto.vote == letter)}
          aria-label={"#{letter}, #{text}"}
          class={[
            "h-14 w-14 rounded-lg border-2 text-2xl font-semibold transition-colors",
            tile(@proto, letter)
          ]}
        >
          {letter}
        </button>
      </div>
      <.emoji_row :if={!@proto.open} id="emoji-a" emojis={@emojis} proto={@proto} />
      <p :if={@proto.open} class="mt-3 text-sm text-steel">
        {if @proto.vote,
          do: "You voted #{@proto.vote}. You can change it while the poll is open.",
          else: "Tap a letter to vote"}
      </p>
      <p :if={!@proto.open and @proto.closed_notice} class="mt-3 text-sm font-medium">
        {closed_text(@proto)}
      </p>
    </div>
    """
  end

  # B: the phone carries the whole Poll. No stream while it is open.
  defp variant_b(assigns) do
    ~H"""
    <div class="p-6">
      <%= if @proto.open do %>
        <p class="mb-1 text-sm text-steel">{@talk.title}</p>
        <h1 class="mb-5 text-2xl font-bold leading-tight">{@question}</h1>
        <div
          id={"letters-b-#{@proto.round}"}
          role="group"
          aria-label={@question}
          class={["flex flex-col gap-2", @proto.guard && "proto-guard"]}
        >
          <button
            :for={{letter, text} <- @options}
            phx-click="proto:vote"
            phx-value-letter={letter}
            aria-pressed={to_string(@proto.vote == letter)}
            class={[
              "flex min-h-14 items-center gap-4 rounded-lg border-2 px-4 py-2 text-left transition-colors",
              tile(@proto, letter)
            ]}
          >
            <span class="w-5 shrink-0 text-xl font-bold">{letter}</span>
            <span class="flex-1 leading-snug">{text}</span>
            <.icon :if={@proto.vote == letter} name="hero-check" class="size-5 shrink-0" />
          </button>
        </div>
        <p class="mt-4 text-sm text-steel">
          {if @proto.vote,
            do: "Vote counted. You can change it while the poll is open.",
            else: "Tap your answer"}
        </p>
      <% else %>
        <h1 class="mb-2 text-2xl font-bold">{@talk.title}</h1>
        <p class="mb-6 text-steel">React live! Your emoji appears on the speaker's screen</p>
        <div :if={@proto.closed_notice} class="mb-4 rounded-lg bg-surface p-4">
          <p class="text-sm text-steel">{@question}</p>
          <p class="font-semibold">{closed_text(@proto)}</p>
        </div>
        <.stream id="stream-b" />
        <.emoji_row id="emoji-b" emojis={@emojis} proto={@proto} />
      <% end %>
    </div>
    """
  end

  # C: the page stays underneath; a full-size pad covers it, so you can vote
  # with your eyes on the slide.
  defp variant_c(assigns) do
    ~H"""
    <div class="p-6" inert={@proto.open}>
      <h1 class="mb-2 text-2xl font-bold">{@talk.title}</h1>
      <p class="mb-6 text-steel">React live! Your emoji appears on the speaker's screen</p>
      <.stream id="stream-c" />
      <.emoji_row id="emoji-c" emojis={@emojis} proto={@proto} />
    </div>
    <div
      :if={@proto.open}
      id={"letters-c-#{@proto.round}"}
      class="proto-sheet absolute inset-x-0 bottom-0 top-16 flex flex-col rounded-t-xl bg-ink p-4 text-canvas"
    >
      <p class="px-1 pb-3 text-lg font-semibold">
        {if @proto.vote, do: "You voted #{@proto.vote}", else: "Vote now: answers are on the slide"}
      </p>
      <div
        role="group"
        aria-label={@question}
        class={[
          "grid flex-1 auto-rows-fr gap-3",
          if(@proto.count > 6, do: "grid-cols-3", else: "grid-cols-2"),
          @proto.guard && "proto-guard"
        ]}
      >
        <button
          :for={{letter, text} <- @options}
          phx-click="proto:vote"
          phx-value-letter={letter}
          aria-pressed={to_string(@proto.vote == letter)}
          aria-label={"#{letter}, #{text}"}
          class={[
            "rounded-lg text-6xl font-bold transition-colors",
            cond do
              @proto.vote == letter -> "bg-mint text-ink"
              @proto.pending == letter -> "animate-pulse bg-steel text-canvas"
              true -> "bg-charcoal text-canvas"
            end
          ]}
        >
          {letter}
        </button>
      </div>
    </div>
    """
  end

  # D: answers typed -> full rows, no stream. Not typed -> tiles, with stream.
  defp variant_d(assigns) do
    ~H"""
    <div id="variant-d" phx-hook=".PollFocus" data-open={to_string(@proto.open)} class="p-6">
      <%= if @proto.open do %>
        <p class="mb-1 text-sm text-steel">{@talk.title}</p>
        <h1
          id="poll-question"
          tabindex="-1"
          class="mb-5 text-2xl font-bold leading-tight outline-none"
        >
          {@question}
        </h1>
      <% else %>
        <h1 class="mb-2 text-2xl font-bold">{@talk.title}</h1>
        <p class="mb-6 text-steel">React live! Your emoji appears on the speaker's screen</p>
      <% end %>
      <.stream :if={!@proto.open or !@proto.answers} id="stream-d" />
      <div
        :if={@proto.open}
        id={"letters-d-#{@proto.round}"}
        role="group"
        aria-labelledby="poll-question"
        class={[
          if(@proto.answers, do: "flex flex-col gap-2", else: "flex flex-wrap gap-3"),
          @proto.guard && "proto-guard"
        ]}
      >
        <button
          :for={{letter, text} <- @options}
          phx-click="proto:vote"
          phx-value-letter={letter}
          aria-pressed={to_string(@proto.vote == letter)}
          class={[
            "rounded-lg border-2 transition-colors",
            if(@proto.answers,
              do: "flex min-h-14 items-center gap-4 px-4 py-2 text-left",
              else: "h-14 w-14 text-2xl font-semibold"
            ),
            tile(@proto, letter)
          ]}
        >
          <span class={@proto.answers && "w-5 shrink-0 text-xl font-bold"}>{letter}</span>
          <span :if={@proto.answers} class="flex-1 leading-snug">{text}</span>
          <.icon
            :if={@proto.answers and @proto.vote == letter}
            name="hero-check"
            class="size-5 shrink-0"
          />
        </button>
      </div>
      <p :if={@proto.open} class="mt-4 text-sm text-steel">
        {cond do
          @proto.vote -> "You voted #{@proto.vote}. You can change it while the poll is open."
          @proto.answers -> "Tap your answer"
          true -> "Tap the letter of your answer on the slide"
        end}
      </p>
      <div
        :if={!@proto.open}
        id="emoji-group-d"
        role="group"
        aria-label="Emoji reactions"
        tabindex="-1"
        class="outline-none"
      >
        <.emoji_row id="emoji-d" emojis={@emojis} proto={@proto} />
      </div>
      <p :if={!@proto.open and @proto.closed_notice} class="mt-3 text-sm font-medium">
        {closed_text(@proto)}
      </p>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".PollFocus">
        // Only moves focus if it was on a button this swap removed.
        export default {
          beforeUpdate() { this.had = this.el.contains(document.activeElement); this.was = this.el.dataset.open },
          updated() {
            if (!this.had || this.was === this.el.dataset.open) return
            const id = this.el.dataset.open === "true" ? "poll-question" : "emoji-group-d"
            document.getElementById(id)?.focus({preventScroll: true})
          }
        }
      </script>
    </div>
    """
  end

  # -- shared bits ---------------------------------------------------------

  defp tile(proto, letter) do
    cond do
      proto.vote == letter -> "border-ink bg-ink text-canvas"
      proto.pending == letter -> "animate-pulse border-ink bg-surface text-ink"
      true -> "border-hairline bg-canvas text-ink"
    end
  end

  defp closed_text(%{vote: nil}), do: "Poll closed"
  defp closed_text(%{vote: vote}), do: "Poll closed. You voted #{vote}."

  attr :id, :string, required: true

  defp stream(assigns) do
    ~H"""
    <div
      id={@id}
      phx-hook="EmojiStream"
      phx-update="ignore"
      class="relative mb-6 h-32 w-full overflow-hidden"
    >
    </div>
    """
  end

  attr :id, :string, required: true
  attr :emojis, :list, required: true
  attr :proto, :map, required: true

  defp emoji_row(assigns) do
    ~H"""
    <div id={@id} class={["flex flex-wrap gap-3", @proto.guard && @proto.round > 0 && "proto-guard"]}>
      <button
        :for={emoji <- @emojis}
        phx-click="proto:react"
        phx-value-emoji={emoji}
        class="text-3xl"
      >
        {emoji}
      </button>
    </div>
    """
  end

  defp slide(assigns) do
    ~H"""
    <div class="hidden lg:block">
      <p class="mb-2 text-sm text-steel">The Speaker's slide</p>
      <div class="relative aspect-video overflow-hidden rounded-lg border border-hairline bg-surface p-8">
        <%= if @open do %>
          <h2 class="mb-4 text-2xl font-bold">{@question}</h2>
          <ul class={["text-base", length(@options) > 5 && "columns-2"]}>
            <li :for={{letter, text} <- @options} class="mb-2 break-inside-avoid">
              <b>{letter}.</b> {text}
            </li>
          </ul>
        <% else %>
          <h2 class="text-2xl font-bold">An ordinary slide</h2>
        <% end %>
        <div
          id="proto-slide-stream"
          phx-hook=".SlideFloat"
          phx-update="ignore"
          class="pointer-events-none absolute inset-0"
        >
        </div>
      </div>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".SlideFloat">
        export default {
          mounted() {
            this.handleEvent("proto_slide_float", ({emojis}) => emojis.forEach((emoji) => {
              const el = document.createElement("span")
              el.textContent = emoji
              el.className = "floating-emoji"
              el.style.left = 60 + Math.random() * 35 + "%"
              el.addEventListener("animationend", () => el.remove())
              this.el.appendChild(el)
            }))
          }
        }
      </script>
    </div>
    """
  end

  defp controls(assigns) do
    assigns = assign(assigns, :name, Map.new(@variants)[assigns.proto.variant])

    ~H"""
    <div
      id="proto-controls"
      phx-hook=".ProtoKeys"
      class="fixed bottom-3 left-1/2 z-50 w-[calc(100%-1.5rem)] max-w-3xl -translate-x-1/2 rounded-xl bg-violet-900 p-3 text-xs text-white shadow-xl"
    >
      <div class="flex flex-wrap items-center gap-2">
        <button
          phx-click="proto:variant"
          phx-value-to="prev"
          aria-label="Previous variant"
          class="rounded bg-white/20 px-3 py-1"
        >
          ←
        </button>
        <b>{@proto.variant} ({@name})</b>
        <button
          phx-click="proto:variant"
          phx-value-to="next"
          aria-label="Next variant"
          class="rounded bg-white/20 px-3 py-1"
        >
          →
        </button>
        <span class="mx-1">|</span>
        <button
          :if={!@proto.open}
          phx-click="proto:open"
          class="rounded bg-white px-3 py-1 font-semibold text-violet-900"
        >
          Open poll
        </button>
        <button :if={!@proto.open} phx-click="proto:open_soon" class="rounded bg-white/20 px-3 py-1">
          Open in 3s
        </button>
        <button
          :if={@proto.open}
          phx-click="proto:close"
          class="rounded bg-white px-3 py-1 font-semibold text-violet-900"
        >
          Close poll
        </button>
        <button phx-click="proto:reset" class="rounded bg-white/20 px-3 py-1">Reset</button>
        <button
          phx-click="proto:count"
          phx-value-by="-1"
          aria-label="Fewer options"
          class="rounded bg-white/20 px-2 py-1"
        >
          −
        </button>
        {@proto.count} options
        <button
          phx-click="proto:count"
          phx-value-by="1"
          aria-label="More options"
          class="rounded bg-white/20 px-2 py-1"
        >
          +
        </button>
        <button
          :for={
            {key, label} <- [
              guard: "Tap guard",
              slow: "Slow network",
              sparkles: "✨ on phone",
              crowd: "Crowd",
              answers: "Answers typed (D)"
            ]
          }
          phx-click="proto:toggle"
          phx-value-key={key}
          aria-pressed={to_string(@proto[key])}
          class={["rounded px-2 py-1", if(@proto[key], do: "bg-emerald-600", else: "bg-white/20")]}
        >
          {label}: {if @proto[key], do: "on", else: "off"}
        </button>
      </div>
      <p class="mt-2 opacity-90">
        Vote: {@proto.vote || "none"} · Screen reader hears: “{@proto.said}”
      </p>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".ProtoKeys">
        export default {
          mounted() {
            this.onKey = (e) => {
              if (e.target.closest("input, textarea, [contenteditable]")) return
              if (e.key === "ArrowLeft") this.pushEvent("proto:variant", {to: "prev"})
              if (e.key === "ArrowRight") this.pushEvent("proto:variant", {to: "next"})
            }
            window.addEventListener("keydown", this.onKey)
          },
          destroyed() { window.removeEventListener("keydown", this.onKey) }
        }
      </script>
    </div>
    """
  end
end
