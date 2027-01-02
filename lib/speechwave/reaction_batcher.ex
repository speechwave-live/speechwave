defmodule Speechwave.ReactionBatcher do
  @moduledoc """
  Collects Participant taps and pushes them to Participant pages in batches,
  along with a ✨ for each Participant's first Vote in a Poll.

  Without batching, every accepted tap was broadcast to every Participant page,
  so the work per second grew with `people x taps per second`. Here the tap
  handler only hands the emoji to this process (`add/3`). A timer then fires
  every `tick_ms` milliseconds (250 by default) and the batcher broadcasts
  one `reactions_batch` message per talk, carrying everything collected since
  the last tick. Each page now receives about four messages a second no matter
  how busy the room is.

  This is a GenServer: a single process that owns some state (here, the
  emoji waiting to be sent) and handles one message at a time. Handling one
  message at a time is what makes it safe for many LiveViews to call `add/3`
  at once, with no locks. Casts (`GenServer.cast/2`) are fire and forget, so a
  tap never waits on the batcher.

  Nothing held here is durable. If the process crashes, its supervisor
  restarts it empty and at most one tick of floating emoji is lost, ✨
  included. Reactions are stored by `Speechwave.Reactions.record_reaction/4` and
  Votes by `Speechwave.Polls.cast_vote/3`.

  Participant pages listen on the PubSub topic `audience:<slug>`. The Chrome
  extension gets every Reaction on its own on `reactions:<slug>`, which this module
  doesn't serve.

  ## First Votes

  `add_first_vote/2` queues a ✨ for a Participant's first Vote in a Poll.
  Participant pages get it among the other emoji. Extensions that support Polls also get one
  `new_votes` message per tick with the number of ✨, which `max_batch` doesn't
  limit. Neither says anything about the Poll, the option or the Participant.

  ## Options

    * `:name` - the registered name (default `#{inspect(__MODULE__)}`)
    * `:tick_ms` - milliseconds between batches, or `:infinity` for no timer.
      Tests use `:infinity` and call `flush/1` themselves.
    * `:max_batch` - most emoji sent per talk per tick (default 50). Past that
      a random sample is sent, since no screen can show more legibly.

  Defaults can be set under `config :speechwave, #{inspect(__MODULE__)}`.
  """
  use GenServer

  @default_tick_ms 250
  @default_max_batch 50

  @vote_emoji "✨"

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc "Queues one emoji for the next batch to the talk with this slug."
  def add(server \\ __MODULE__, slug, emoji) do
    GenServer.cast(server, {:add, slug, emoji})
  end

  @doc "Queues a ✨ for a Participant's first Vote in a Poll of the talk with this slug."
  def add_first_vote(server \\ __MODULE__, slug) do
    GenServer.cast(server, {:add_first_vote, slug})
  end

  @doc """
  Sends the calling process a `new_votes` broadcast, at most one per tick, when
  Participants of the talk with this slug cast their first Votes.
  """
  def subscribe_to_new_votes(slug),
    do: Phoenix.PubSub.subscribe(Speechwave.PubSub, new_votes_topic(slug))

  defp new_votes_topic(slug), do: "new_votes:#{slug}"

  @doc "Milliseconds between batches, unless a batcher was started with its own `:tick_ms`."
  def tick_ms do
    :speechwave
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:tick_ms, @default_tick_ms)
  end

  @doc """
  Sends everything pending right now, as a tick would. Waits until it is sent.
  Meant for tests, which cannot sleep until the next tick.
  """
  def flush(server \\ __MODULE__) do
    GenServer.call(server, :flush)
  end

  @impl true
  def init(opts) do
    config = Application.get_env(:speechwave, __MODULE__, [])

    state = %{
      pending: %{},
      # The number of first Votes since the last tick, by slug.
      first_votes: %{},
      tick_ms: Keyword.get(opts, :tick_ms, tick_ms()),
      max_batch:
        Keyword.get(opts, :max_batch, Keyword.get(config, :max_batch, @default_max_batch))
    }

    schedule_tick(state)
    {:ok, state}
  end

  @impl true
  def handle_cast({:add, slug, emoji}, state), do: {:noreply, put_emoji(state, slug, emoji)}

  def handle_cast({:add_first_vote, slug}, state) do
    state = put_emoji(state, slug, @vote_emoji)
    {:noreply, %{state | first_votes: Map.update(state.first_votes, slug, 1, &(&1 + 1))}}
  end

  @impl true
  def handle_call(:flush, _from, state) do
    {:reply, :ok, send_batches(state)}
  end

  @impl true
  def handle_info(:tick, state) do
    state = send_batches(state)
    schedule_tick(state)
    {:noreply, state}
  end

  defp schedule_tick(%{tick_ms: :infinity}), do: :ok
  defp schedule_tick(%{tick_ms: tick_ms}), do: Process.send_after(self(), :tick, tick_ms)

  # Newest first, because prepending to a list is cheap. Reversed on send.
  defp put_emoji(state, slug, emoji),
    do: %{state | pending: Map.update(state.pending, slug, [emoji], &[emoji | &1])}

  defp send_batches(%{pending: pending, max_batch: max_batch} = state) do
    for {slug, newest_first} <- pending do
      emojis = newest_first |> Enum.reverse() |> cap(max_batch)

      SpeechwaveWeb.Endpoint.broadcast("audience:#{slug}", "reactions_batch", %{emojis: emojis})
    end

    for {slug, count} <- state.first_votes do
      SpeechwaveWeb.Endpoint.broadcast(new_votes_topic(slug), "new_votes", %{
        emoji: @vote_emoji,
        count: count
      })
    end

    %{state | pending: %{}, first_votes: %{}}
  end

  defp cap(emojis, max_batch) when length(emojis) <= max_batch, do: emojis
  defp cap(emojis, max_batch), do: Enum.take_random(emojis, max_batch)
end
