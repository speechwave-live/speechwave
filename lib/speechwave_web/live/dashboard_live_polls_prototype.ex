defmodule SpeechwaveWeb.DashboardLivePollsPrototype do
  @moduledoc """
  PROTOTYPE, throwaway. Never merge to main.

  Question (issue #58): what does the Speaker see and do to set up a Poll?

  Three variants on the existing `/dashboard` page, switchable via `?variant=`:

    * A - a Polls section inside the selected Talk's panel, with a short form
    * B - a full-width editor where the Speaker fills in a picture of the slide
    * C - a Polls page per Talk, where the Speaker pastes the slide's text

    * D - the outcome of round one: C's page, A's form and checklist, and B's
      slide pictures when there are no Polls

  Polls and Votes are stubs held in LiveView memory. Nothing is saved.
  """
  use SpeechwaveWeb, :html

  import Phoenix.LiveView, only: [push_patch: 2]

  @variants [
    {"A", "In the talk panel"},
    {"B", "Fill in the slide"},
    {"C", "Paste the slide"},
    {"D", "Combined"}
  ]
  @keys Enum.map(@variants, &elem(&1, 0))
  @min 2

  # -- state ---------------------------------------------------------------

  def apply_params(%{"variant" => v}, socket) when v in @keys do
    if socket.assigns[:proto],
      do: put(socket, variant: v, draft: nil, confirm: nil, page: false),
      else:
        assign(socket, :proto, %{
          variant: v,
          polls: samples(),
          draft: nil,
          confirm: nil,
          page: false,
          max: 8,
          active: false,
          saved: nil,
          next: 100
        })
  end

  def apply_params(_params, socket), do: assign(socket, :proto, nil)

  defp samples do
    [
      poll(1, "Which database do you reach for first?", [
        {"PostgreSQL", 24},
        {"SQLite", 11},
        {"MySQL or MariaDB", 4},
        {"Something else", 2}
      ]),
      poll(2, "How many years have you written Elixir?", [{"", 0}, {"", 0}, {"", 0}]),
      poll(3, "Would you use this at work?", [{"Yes", 0}, {"No", 0}, {"Not sure yet", 0}])
    ]
  end

  defp poll(id, title, options) do
    options =
      for {{text, votes}, i} <- Enum.with_index(options),
          do: %{id: id * 10 + i, text: text, votes: votes}

    %{id: id, title: title, options: options}
  end

  def event("variant", %{"to" => to}, socket) do
    step = if to == "next", do: 1, else: -1
    i = Enum.find_index(@keys, &(&1 == socket.assigns.proto.variant))
    v = Enum.at(@keys, rem(i + step + length(@keys), length(@keys)))
    push_patch(socket, to: ~p"/dashboard?variant=#{v}")
  end

  def event("samples", _, s), do: put(s, polls: samples(), draft: nil, confirm: nil, saved: nil)
  def event("empty", _, s), do: put(s, polls: [], draft: nil, confirm: nil, saved: nil)
  def event("max", %{"n" => n}, s), do: put(s, max: String.to_integer(n))
  def event("active", _, s), do: put(s, active: !s.assigns.proto.active, confirm: nil)

  def event("page", %{"open" => open}, s), do: put(s, page: open == "true", draft: nil)

  def event("new", _, s) do
    {ids, s} = ids(s, 4)
    options = Enum.map(ids, &%{id: &1, text: "", votes: 0})
    draft(s, %{id: nil, title: "", options: options, typed: false, paste: "", errors: %{}})
  end

  def event("edit", %{"id" => id}, s) do
    p = find(s, id)
    typed = Enum.any?(p.options, &(&1.text != ""))
    paste = Enum.join([p.title | if(typed, do: Enum.map(p.options, & &1.text), else: [])], "\n")
    draft(s, Map.merge(p, %{typed: typed, paste: paste, errors: %{}}))
  end

  def event("cancel", _, s), do: put(s, draft: nil, confirm: nil)
  def event("keep", _, s), do: put(s, confirm: nil)

  def event("typed", _, s) do
    d = s.assigns.proto.draft
    draft(s, %{d | typed: !d.typed, errors: %{}})
  end

  def event("add", _, s) do
    d = s.assigns.proto.draft

    if length(d.options) < s.assigns.proto.max do
      {[id], s} = ids(s, 1)
      draft(s, %{d | options: d.options ++ [%{id: id, text: "", votes: 0}]})
    else
      s
    end
  end

  def event("remove", params, s) do
    d = s.assigns.proto.draft
    id = params["id"] || to_string(List.last(d.options).id)

    if length(d.options) > @min,
      do: draft(s, %{d | options: Enum.reject(d.options, &(to_string(&1.id) == id))}),
      else: s
  end

  def event("move", %{"id" => id, "by" => by}, s) do
    d = s.assigns.proto.draft
    i = Enum.find_index(d.options, &(to_string(&1.id) == id))
    to = i + String.to_integer(by)

    if to in 0..(length(d.options) - 1),
      do: draft(s, %{d | options: Enum.slide(d.options, i, to)}),
      else: s
  end

  # Keeps the draft in step with what is typed.
  def event("change", params, s) do
    d = s.assigns.proto.draft

    if Map.has_key?(params, "paste") do
      {title, texts} = parse(params["paste"])
      n = if texts == [], do: length(d.options), else: length(texts)
      {ids, s} = ids(s, n)

      options =
        for i <- 0..(n - 1)//1 do
          old = Enum.at(d.options, i) || %{id: Enum.at(ids, i), votes: 0}
          Map.put(old, :text, Enum.at(texts, i) || "")
        end

      draft(s, %{d | paste: params["paste"], title: title, options: options, typed: texts != []})
    else
      opts = params["opt"] || %{}
      options = Enum.map(d.options, &%{&1 | text: Map.get(opts, to_string(&1.id), &1.text)})
      draft(s, %{d | title: params["title"] || d.title, options: options})
    end
  end

  def event("save", params, s) do
    s = event("change", params, s)
    d = clean(s.assigns.proto.draft, s.assigns.proto.variant)
    errors = errors(d, s.assigns.proto)
    lost = lost_votes(d, s.assigns.proto)

    cond do
      errors != %{} -> draft(s, %{s.assigns.proto.draft | errors: errors})
      lost > 0 and s.assigns.proto.confirm != :lose -> put(s, confirm: :lose)
      true -> commit(s, d)
    end
  end

  def event("delete", %{"id" => id}, s) do
    put(s, polls: Enum.reject(s.assigns.proto.polls, &(to_string(&1.id) == id)), draft: nil)
  end

  defp clean(d, variant) do
    # B has no "type the answers" switch: blank boxes simply mean letters only.
    texts? = d.typed or variant == "B"
    trim = &if(texts?, do: String.trim(&1), else: "")
    options = Enum.map(d.options, &%{&1 | text: trim.(&1.text)})
    %{d | title: String.trim(d.title), options: options}
  end

  defp errors(d, proto) do
    filled = Enum.count(d.options, &(&1.text != ""))
    n = length(d.options)

    same? = &(&1.id != d.id and normal(&1.title) == normal(d.title))

    %{}
    |> add(d.title == "", :title, "Type the title of your slide.")
    |> add(
      d.title != "" and Enum.any?(proto.polls, same?),
      :title,
      "Another poll in this talk has this title. Each poll needs its own."
    )
    |> add(
      filled in 1..(n - 1)//1 or (filled == 0 and d.typed),
      :options,
      "#{n - filled} of #{n} answers are blank. Fill in every answer, or clear them all to use letters only."
    )
    |> add(n not in @min..proto.max, :options, "A poll needs #{@min} to #{proto.max} options.")
  end

  defp add(map, true, key, msg), do: Map.put_new(map, key, msg)
  defp add(map, false, _, _), do: map

  defp normal(t),
    do:
      t |> String.downcase() |> String.replace(~r/\s+/, " ") |> String.replace(~r/[?!.:…]+$/u, "")

  # Past Sessions keep their own copy of the Poll, so only an Active session's
  # Votes can be lost. The sample Votes stand in for those.
  defp lost_votes(%{id: nil}, _), do: 0
  defp lost_votes(_, %{active: false}), do: 0

  defp lost_votes(d, proto) do
    kept = MapSet.new(d.options, & &1.id)
    old = Enum.find(proto.polls, &(&1.id == d.id))
    old.options |> Enum.reject(&(&1.id in kept)) |> Enum.map(& &1.votes) |> Enum.sum()
  end

  defp commit(s, d) do
    polls = s.assigns.proto.polls
    {[new], s} = ids(s, 1)
    p = %{id: d.id || new, title: d.title, options: d.options}

    polls =
      if d.id, do: Enum.map(polls, &if(&1.id == d.id, do: p, else: &1)), else: polls ++ [p]

    put(s, polls: polls, draft: nil, confirm: nil, saved: if(d.id, do: nil, else: p.id))
  end

  # First line is the title, the rest are answers. "A.", "1)", "-" and "•" are dropped.
  defp parse(text) do
    lines =
      text
      |> String.split("\n")
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    strip = &String.replace(&1, ~r/^([A-Ha-h1-9][.)]|[-*•])\s+/u, "")
    {List.first(lines) || "", lines |> Enum.drop(1) |> Enum.map(strip)}
  end

  defp ids(s, n) do
    next = s.assigns.proto.next
    {Enum.to_list(next..(next + n - 1)//1), put(s, next: next + n)}
  end

  defp find(s, id), do: Enum.find(s.assigns.proto.polls, &(to_string(&1.id) == id))
  defp draft(s, d), do: put(s, draft: d, confirm: nil, saved: nil)
  defp put(s, kv), do: assign(s, :proto, Map.merge(s.assigns.proto, Map.new(kv)))

  # -- shared bits ---------------------------------------------------------

  defp letter(i), do: <<?A + i>>
  defp votes(p), do: p.options |> Enum.map(& &1.votes) |> Enum.sum()
  defp typed?(p), do: Enum.any?(p.options, &(&1.text != ""))

  defp btn,
    do: "rounded-lg bg-indigo-600 px-4 py-2 text-sm font-medium text-white hover:bg-indigo-700"

  defp quiet, do: "rounded-lg px-3 py-2 text-sm text-gray-600 hover:bg-gray-100"

  defp field(error),
    do: [
      "w-full rounded-lg border bg-white px-3 py-2 text-sm text-gray-900 placeholder:text-gray-400",
      if(error, do: "border-red-500", else: "border-gray-300")
    ]

  defp delete_text(p) do
    if votes(p) == 0,
      do: "Delete this poll?",
      else: "Delete this poll? Results from sessions that used it are kept."
  end

  attr :msg, :string, default: nil

  defp error(assigns) do
    ~H"""
    <p :if={@msg} role="alert" class="mt-1 text-sm text-red-600">{@msg}</p>
    """
  end

  attr :proto, :map, required: true

  defp lose_warning(assigns) do
    assigns = assign(assigns, :lost, lost_votes(assigns.proto.draft, assigns.proto))

    ~H"""
    <div
      :if={@proto.confirm == :lose}
      role="alert"
      class="rounded-lg border border-amber-300 bg-amber-50 p-3 text-sm text-amber-900"
    >
      <p>
        You removed an option that has {@lost} votes in the session running now. Saving deletes those votes. Past sessions don't change.
      </p>
      <div class="mt-2 flex gap-2">
        <button type="submit" class="rounded-lg bg-amber-700 px-3 py-1.5 font-medium text-white">
          Save and delete {@lost} votes
        </button>
        <button type="button" phx-click="proto:keep" class="px-3 py-1.5">Keep editing</button>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :text, :string, required: true

  defp copy(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      phx-hook="CopyToClipboard"
      data-clipboard-text={@text}
      data-flash-message="Poll title copied to clipboard"
      class="inline-flex items-center gap-1 text-xs font-medium text-indigo-600 hover:text-indigo-800"
    >
      <.icon name="hero-clipboard-document" class="copy-icon-idle h-4 w-4" />
      <.icon name="hero-clipboard-document-check" class="copy-icon-copied hidden h-4 w-4" />
      Copy title
    </button>
    """
  end

  attr :poll, :map, required: true

  defp actions(assigns) do
    ~H"""
    <button
      type="button"
      phx-click="proto:edit"
      phx-value-id={@poll.id}
      title="Edit"
      class="p-1 text-gray-400 hover:text-gray-600"
    >
      <.icon name="hero-pencil" class="h-4 w-4" />
    </button>
    <button
      type="button"
      phx-click="proto:delete"
      phx-value-id={@poll.id}
      data-confirm={delete_text(@poll)}
      title="Delete"
      class="p-1 text-gray-400 hover:text-red-600"
    >
      <.icon name="hero-trash" class="h-4 w-4" />
    </button>
    """
  end

  # -- A: section in the talk panel -----------------------------------------

  attr :proto, :map, required: true

  def panel(%{proto: %{variant: "A"}} = assigns) do
    ~H"""
    <div id="polls-panel" class="mt-4 border-t border-gray-100 pt-4">
      <div class="mb-3 flex items-center justify-between">
        <h3 class="text-sm font-semibold text-gray-600">Polls</h3>
        <button
          :if={!@proto.draft}
          phx-click="proto:new"
          class="text-sm font-medium text-indigo-600 hover:text-indigo-800"
        >
          + Add a poll
        </button>
      </div>
      <p :if={@proto.polls == [] and !@proto.draft} class="text-sm text-gray-500">
        No polls yet. A poll opens on its own when you show its slide.
      </p>
      <ul class="space-y-2">
        <li :for={p <- @proto.polls} class="rounded-lg bg-gray-50 p-3 text-sm">
          <%= if @proto.draft && @proto.draft.id == p.id do %>
            <.form_a proto={@proto} />
          <% else %>
            <p class="font-medium text-gray-900">{p.title}</p>
            <div class="mt-1 flex items-center justify-between">
              <span class="text-xs text-gray-500">
                {length(p.options)} options{if !typed?(p), do: ", letters only"}
              </span>
              <span><.actions poll={p} /></span>
            </div>
            <.checklist :if={@proto.saved == p.id} poll={p} />
          <% end %>
        </li>
        <li :if={@proto.draft && !@proto.draft.id} class="rounded-lg bg-gray-50 p-3">
          <.form_a proto={@proto} />
        </li>
      </ul>
    </div>
    """
  end

  def panel(%{proto: %{variant: v}} = assigns) when v in ["C", "D"] do
    ~H"""
    <div class="mt-4 border-t border-gray-100 pt-4">
      <button
        phx-click="proto:page"
        phx-value-open="true"
        class="flex w-full items-center justify-between rounded-lg bg-gray-50 p-3 text-sm font-medium text-gray-800 hover:bg-gray-100"
      >
        <span>Polls ({length(@proto.polls)})</span>
        <.icon name="hero-chevron-right" class="h-4 w-4" />
      </button>
    </div>
    """
  end

  def panel(assigns), do: ~H""

  defp form_a(assigns) do
    ~H"""
    <form id="poll-form-a" phx-change="proto:change" phx-submit="proto:save" class="space-y-3">
      <div>
        <label for="poll-title" class="mb-1 block text-sm font-medium text-gray-700">
          Slide title
        </label>
        <input
          id="poll-title"
          name="title"
          value={@proto.draft.title}
          autocomplete="off"
          class={field(@proto.draft.errors[:title])}
        />
        <.error msg={@proto.draft.errors[:title]} />
        <p class="mt-1 text-xs text-gray-500">
          Use the same words as the title on your slide.
        </p>
      </div>
      <div class="flex items-center gap-3 text-sm text-gray-700">
        <span class="font-medium">Options</span>
        <button
          type="button"
          phx-click="proto:remove"
          aria-label="One fewer"
          disabled={length(@proto.draft.options) == 2}
          class="h-8 w-8 rounded-lg border border-gray-300 bg-white disabled:opacity-40"
        >
          −
        </button>
        <span aria-live="polite" class="w-4 text-center">{length(@proto.draft.options)}</span>
        <button
          type="button"
          phx-click="proto:add"
          aria-label="One more"
          disabled={length(@proto.draft.options) >= @proto.max}
          class="h-8 w-8 rounded-lg border border-gray-300 bg-white disabled:opacity-40"
        >
          +
        </button>
        <span class="text-xs text-gray-500">A to {letter(length(@proto.draft.options) - 1)}</span>
      </div>
      <label class="flex items-start gap-2 text-sm text-gray-700">
        <input
          type="checkbox"
          checked={@proto.draft.typed}
          phx-click="proto:typed"
          class="mt-1"
        />
        <span>
          Provide the answers too
          <span class="block text-xs text-gray-500">
            Phones and results show them. This helps people who can't see your slide.
          </span>
        </span>
      </label>
      <div :if={@proto.draft.typed} class="space-y-2">
        <div :for={{o, i} <- Enum.with_index(@proto.draft.options)} class="flex items-center gap-2">
          <span class="w-4 text-sm font-semibold text-gray-500">{letter(i)}</span>
          <input
            id={"opt-#{o.id}"}
            name={"opt[#{o.id}]"}
            value={o.text}
            aria-label={"Answer #{letter(i)}"}
            autocomplete="off"
            class={field(@proto.draft.errors[:options] && String.trim(o.text) == "")}
          />
          <button
            :for={{by, dir, off} <- [{-1, "up", 0}, {1, "down", length(@proto.draft.options) - 1}]}
            type="button"
            phx-click="proto:move"
            phx-value-id={o.id}
            phx-value-by={by}
            aria-label={"Move answer #{letter(i)} #{dir}"}
            disabled={i == off}
            class="text-gray-400 hover:text-gray-700 disabled:opacity-30"
          >
            <.icon :if={dir == "up"} name="hero-chevron-up" class="h-4 w-4" />
            <.icon :if={dir == "down"} name="hero-chevron-down" class="h-4 w-4" />
          </button>
          <button
            type="button"
            phx-click="proto:remove"
            phx-value-id={o.id}
            aria-label={"Remove answer #{letter(i)}"}
            disabled={length(@proto.draft.options) == 2}
            class="text-gray-400 hover:text-red-600 disabled:opacity-30"
          >
            <.icon name="hero-x-mark" class="h-4 w-4" />
          </button>
        </div>
        <.error msg={@proto.draft.errors[:options]} />
      </div>
      <.lose_warning proto={@proto} />
      <div :if={!@proto.confirm} class="flex gap-2">
        <button type="submit" class={btn()}>Save poll</button>
        <button type="button" phx-click="proto:cancel" class={quiet()}>Cancel</button>
      </div>
    </form>
    """
  end

  # -- B: fill in a picture of the slide ------------------------------------

  attr :proto, :map, required: true
  attr :talk, :map, default: nil

  def wide(%{proto: %{variant: "B"}, talk: %{}} = assigns) do
    ~H"""
    <section id="polls-wide" class="mt-6 rounded-xl border border-gray-200 bg-white p-6 shadow-sm">
      <h2 class="mb-4 text-lg font-semibold text-gray-800">Polls in {@talk.title}</h2>
      <div class="mb-6 flex flex-wrap gap-2">
        <button
          :for={p <- @proto.polls}
          phx-click="proto:edit"
          phx-value-id={p.id}
          class={[
            "max-w-xs truncate rounded-lg border px-3 py-2 text-sm",
            if(@proto.draft && @proto.draft.id == p.id,
              do: "border-indigo-600 bg-indigo-50 text-indigo-800",
              else: "border-gray-300 text-gray-700 hover:bg-gray-50"
            )
          ]}
        >
          {p.title}
        </button>
        <button
          phx-click="proto:new"
          class="rounded-lg border border-dashed border-gray-400 px-3 py-2 text-sm text-gray-700"
        >
          + New poll
        </button>
      </div>
      <p :if={!@proto.draft} class="text-sm text-gray-500">
        {if @proto.saved,
          do: "Poll saved. Make these two slides in your deck and it runs by itself.",
          else: "Pick a poll to edit it, or start a new one."}
      </p>
      <form
        :if={@proto.draft}
        id="poll-form-b"
        phx-change="proto:change"
        phx-submit="proto:save"
        class="space-y-4"
      >
        <div class="grid gap-6 md:grid-cols-2">
          <div>
            <p class="mb-2 text-sm font-medium text-gray-700">1. Your poll slide</p>
            <div class="flex aspect-video flex-col rounded border border-gray-300 bg-white p-4 shadow">
              <input
                id="slide-title"
                name="title"
                value={@proto.draft.title}
                placeholder="Slide title"
                aria-label="Slide title"
                autocomplete="off"
                class="mb-2 w-full border-0 border-b border-dashed border-gray-400 bg-transparent px-1 py-1 text-lg font-semibold text-gray-900"
              />
              <div class="flex-1 space-y-0.5 overflow-y-auto">
                <div
                  :for={{o, i} <- Enum.with_index(@proto.draft.options)}
                  class="flex items-center gap-2 text-sm"
                >
                  <b class="w-4">{letter(i)}</b>
                  <input
                    id={"slide-opt-#{o.id}"}
                    name={"opt[#{o.id}]"}
                    value={o.text}
                    placeholder="Answer (optional)"
                    aria-label={"Answer #{letter(i)}"}
                    autocomplete="off"
                    class="min-w-0 flex-1 border-0 border-b border-dashed border-gray-300 bg-transparent px-1 py-0.5 text-sm text-gray-900"
                  />
                  <button
                    :if={length(@proto.draft.options) > 2}
                    type="button"
                    phx-click="proto:remove"
                    phx-value-id={o.id}
                    aria-label={"Remove answer #{letter(i)}"}
                    class="text-gray-400 hover:text-red-600"
                  >
                    <.icon name="hero-x-mark" class="h-4 w-4" />
                  </button>
                </div>
                <button
                  :if={length(@proto.draft.options) < @proto.max}
                  type="button"
                  phx-click="proto:add"
                  class="text-sm text-indigo-600"
                >
                  + Option
                </button>
              </div>
            </div>
            <p class="mt-2 text-xs text-gray-500">
              The title must match your slide. Leave every answer blank to show only letters on
              phones. Typing them helps people who can't see the slide.
            </p>
          </div>
          <div>
            <p class="mb-2 text-sm font-medium text-gray-700">2. The slide right after it</p>
            <div class="flex aspect-video flex-col rounded border border-gray-300 bg-white p-4 shadow">
              <div class="mb-2 h-6 text-center text-xs text-gray-400">Leave this slide empty</div>
              <div class="flex flex-1 flex-col justify-center gap-1 rounded bg-gray-900 p-3 text-xs text-white">
                <div
                  :for={{o, i} <- Enum.with_index(@proto.draft.options)}
                  class="flex items-center gap-2"
                >
                  <b>{letter(i)}</b>
                  <span class="w-24 truncate">{o.text}</span>
                  <span
                    class="h-2 rounded bg-indigo-400"
                    style={"width: #{rem(i * 37 + 41, 50) + 5}%"}
                  >
                  </span>
                </div>
              </div>
            </div>
            <p class="mt-2 text-xs text-gray-500">
              Speechwave draws the results here. These bars are an example.
            </p>
          </div>
        </div>
        <.error msg={@proto.draft.errors[:title]} />
        <.error msg={@proto.draft.errors[:options]} />
        <.lose_warning proto={@proto} />
        <div :if={!@proto.confirm} class="flex items-center gap-2">
          <button type="submit" class={btn()}>Save poll</button>
          <button type="button" phx-click="proto:cancel" class={quiet()}>Cancel</button>
          <.copy :if={@proto.draft.title != ""} id="copy-b" text={@proto.draft.title} />
          <button
            :if={@proto.draft.id}
            type="button"
            phx-click="proto:delete"
            phx-value-id={@proto.draft.id}
            data-confirm={delete_text(@proto.draft)}
            class="ml-auto text-sm text-red-600"
          >
            Delete poll
          </button>
        </div>
      </form>
    </section>
    """
  end

  def wide(assigns), do: ~H""

  attr :poll, :map, required: true

  defp checklist(assigns) do
    ~H"""
    <div class="mt-2 rounded-lg border border-green-200 bg-green-50 p-3 text-sm text-green-900">
      <p class="font-medium">Now add two slides to your deck</p>
      <ol class="mt-1 list-decimal space-y-1 pl-5">
        <li>
          A slide with exactly this title, and your options lettered A to {letter(
            length(@poll.options) - 1
          )}. <.copy id={"copy-check-#{@poll.id}"} text={@poll.title} />
        </li>
        <li>Right after it, a slide with room for the results.</li>
      </ol>
    </div>
    """
  end

  # -- D: the combined page ---------------------------------------------------

  attr :proto, :map, required: true
  attr :talk, :map, required: true

  def page(%{proto: %{variant: "D"}} = assigns) do
    ~H"""
    <div id="polls-page-d" class="min-h-screen bg-gray-50 p-8 pb-40">
      <div class="mx-auto max-w-2xl">
        <button
          phx-click="proto:page"
          phx-value-open="false"
          class="mb-4 text-sm text-gray-600 hover:text-gray-900"
        >
          ← Dashboard
        </button>
        <div class="mb-6 flex items-end justify-between gap-4">
          <div>
            <h1 class="text-2xl font-bold text-gray-900">Polls</h1>
            <p class="text-gray-600">{@talk.title}</p>
          </div>
          <button :if={!@proto.draft} phx-click="proto:new" class={btn()}>Add a poll</button>
        </div>

        <div :if={@proto.polls == [] and !@proto.draft} id="polls-empty">
          <p class="mb-4 text-sm text-gray-700">
            Each poll uses two slides in a row. Show the first and voting opens. Move to the second
            and the results appear.
          </p>
          <div class="grid gap-6 sm:grid-cols-2">
            <div>
              <div class="aspect-video rounded border border-gray-300 bg-white p-4 text-sm text-gray-900 shadow">
                <p class="mb-2 font-semibold">Which database do you reach for first?</p>
                <p :for={{t, i} <- Enum.with_index(["PostgreSQL", "SQLite", "Something else"])}>
                  <b class="mr-2">{letter(i)}</b>{t}
                </p>
              </div>
              <p class="mt-2 text-sm text-gray-700">1. Your question and its lettered options</p>
            </div>
            <div>
              <div class="flex aspect-video flex-col rounded border border-gray-300 bg-white p-4 shadow">
                <div class="flex flex-1 flex-col justify-center gap-2 rounded bg-gray-900 p-3 text-xs text-white">
                  <div :for={{w, i} <- Enum.with_index([60, 30, 10])} class="flex items-center gap-2">
                    <b>{letter(i)}</b>
                    <span class="h-2 rounded bg-indigo-400" style={"width: #{w}%"}></span>
                    {w}%
                  </div>
                </div>
              </div>
              <p class="mt-2 text-sm text-gray-700">2. An empty slide, where the results are drawn</p>
            </div>
          </div>
        </div>

        <div
          :if={@proto.draft && !@proto.draft.id}
          class="mb-6 rounded-xl border border-gray-300 bg-white p-5"
        >
          <.form_a proto={@proto} />
        </div>

        <div :if={@proto.polls != []} class="divide-y divide-gray-200 border-y border-gray-200">
          <div :for={p <- @proto.polls} class="py-5">
            <%= if @proto.draft && @proto.draft.id == p.id do %>
              <.form_a proto={@proto} />
            <% else %>
              <div class="flex items-start justify-between gap-4">
                <h2 class="font-semibold text-gray-900">{p.title}</h2>
                <span class="shrink-0"><.actions poll={p} /></span>
              </div>
              <ol :if={typed?(p)} class="mt-2 space-y-1 text-sm text-gray-700">
                <li :for={{o, i} <- Enum.with_index(p.options)}>
                  <b class="mr-2">{letter(i)}</b>{o.text}
                </li>
              </ol>
              <p :if={!typed?(p)} class="mt-2 text-sm text-gray-700">
                Letters A to {letter(length(p.options) - 1)}
              </p>
              <.checklist :if={@proto.saved == p.id} poll={p} />
              <div :if={@proto.saved != p.id} class="mt-3 flex gap-4 text-xs text-gray-500">
                <.copy id={"copy-d-#{p.id}"} text={p.title} />
                <span :if={votes(p) > 0}>{votes(p)} votes so far</span>
              </div>
            <% end %>
          </div>
        </div>
      </div>
    </div>
    """
  end

  # -- C: a page per Talk, paste the slide's text -----------------------------

  def page(assigns) do
    ~H"""
    <div id="polls-page" class="min-h-screen bg-gray-50 p-8 pb-40">
      <div class="mx-auto max-w-2xl">
        <button
          phx-click="proto:page"
          phx-value-open="false"
          class="mb-4 text-sm text-gray-600 hover:text-gray-900"
        >
          ← Dashboard
        </button>
        <h1 class="text-2xl font-bold text-gray-900">Polls</h1>
        <p class="mb-6 text-gray-600">{@talk.title}</p>

        <div class="mb-8 text-sm leading-relaxed text-gray-700">
          Each poll needs two slides in a row: one with the poll's title and its lettered options, then
          one left empty for the results. Show the first and voting opens. Move on and the results appear.
        </div>

        <.form_c :if={@proto.draft && !@proto.draft.id} proto={@proto} />
        <button :if={!@proto.draft} phx-click="proto:new" class={btn()}>Add a poll</button>

        <div class="mt-8 divide-y divide-gray-200 border-y border-gray-200">
          <div :for={p <- @proto.polls} class="py-5">
            <%= if @proto.draft && @proto.draft.id == p.id do %>
              <.form_c proto={@proto} />
            <% else %>
              <div class="flex items-start justify-between gap-4">
                <h2 class="font-semibold text-gray-900">{p.title}</h2>
                <span class="shrink-0"><.actions poll={p} /></span>
              </div>
              <ol :if={typed?(p)} class="mt-2 space-y-1 text-sm text-gray-700">
                <li :for={{o, i} <- Enum.with_index(p.options)}>
                  <b class="mr-2">{letter(i)}</b>{o.text}
                </li>
              </ol>
              <p :if={!typed?(p)} class="mt-2 text-sm text-gray-700">
                Letters A to {letter(length(p.options) - 1)}
              </p>
              <div class="mt-3 flex gap-4 text-xs text-gray-500">
                <.copy id={"copy-c-#{p.id}"} text={p.title} />
                <span :if={votes(p) > 0}>{votes(p)} votes so far</span>
              </div>
            <% end %>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp form_c(assigns) do
    ~H"""
    <form
      id="poll-form-c"
      phx-change="proto:change"
      phx-submit="proto:save"
      class="space-y-3 rounded-xl border border-gray-300 bg-white p-5"
    >
      <label for="paste" class="block text-sm font-medium text-gray-800">
        Paste the text of your slide
      </label>
      <textarea
        id="paste"
        name="paste"
        rows="6"
        placeholder="Which database do you reach for first?\nPostgreSQL\nSQLite\nSomething else"
        class={field(@proto.draft.errors != %{})}
      >{Phoenix.HTML.Form.normalize_value("textarea", @proto.draft.paste)}</textarea>
      <p class="text-xs text-gray-500">
        The first line is the title. Each line after it is an answer. Answers are optional, but they
        help people who can't see the slide.
      </p>
      <div :if={@proto.draft.title != ""} class="rounded-lg bg-gray-50 p-3 text-sm text-gray-800">
        <p class="font-semibold">{@proto.draft.title}</p>
        <ol :if={@proto.draft.typed} class="mt-1">
          <li :for={{o, i} <- Enum.with_index(@proto.draft.options)}>
            <b class="mr-2">{letter(i)}</b>{o.text}
          </li>
        </ol>
        <div :if={!@proto.draft.typed} class="mt-2 flex items-center gap-3">
          No answers, so how many letters?
          <button type="button" phx-click="proto:remove" aria-label="One fewer" class="px-2">
            −
          </button>
          <b>A to {letter(length(@proto.draft.options) - 1)}</b>
          <button type="button" phx-click="proto:add" aria-label="One more" class="px-2">+</button>
        </div>
      </div>
      <.error msg={@proto.draft.errors[:title]} />
      <.error msg={@proto.draft.errors[:options]} />
      <.lose_warning proto={@proto} />
      <div :if={!@proto.confirm} class="flex gap-2">
        <button type="submit" class={btn()}>Save poll</button>
        <button type="button" phx-click="proto:cancel" class={quiet()}>Cancel</button>
      </div>
    </form>
    """
  end

  # -- switcher --------------------------------------------------------------

  attr :proto, :map, required: true

  def controls(assigns) do
    assigns = assign(assigns, :name, Map.new(@variants)[assigns.proto.variant])

    ~H"""
    <div
      id="proto-controls"
      phx-hook=".ProtoKeys"
      class="fixed bottom-3 left-1/2 z-50 flex -translate-x-1/2 flex-wrap items-center gap-2 rounded-xl bg-violet-900 p-3 text-xs text-white shadow-xl"
    >
      <button
        :for={{to, arrow} <- [{"prev", "←"}, {"next", "→"}]}
        phx-click="proto:variant"
        phx-value-to={to}
        aria-label={"#{to} variant"}
        class="rounded bg-white/20 px-3 py-1"
      >
        {arrow}
      </button>
      <b>{@proto.variant} ({@name})</b>
      <span>|</span>
      <button phx-click="proto:samples" class="rounded bg-white/20 px-2 py-1">Sample polls</button>
      <button
        phx-click="proto:active"
        class={[
          "rounded px-2 py-1",
          if(@proto.active, do: "bg-white text-violet-900", else: "bg-white/20")
        ]}
      >
        Active session
      </button>
      <button phx-click="proto:empty" class="rounded bg-white/20 px-2 py-1">No polls</button>
      <button
        :for={n <- [6, 8]}
        phx-click="proto:max"
        phx-value-n={n}
        class={[
          "rounded px-2 py-1",
          if(@proto.max == n, do: "bg-white text-violet-900", else: "bg-white/20")
        ]}
      >
        Max {n}
      </button>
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
