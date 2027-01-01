defmodule Speechwave.CurrentSlides do
  @moduledoc """
  Remembers which slide each Talk is showing, so a Participant who joins
  mid-slide, or whose page reconnects, starts on the right slide.

  The Chrome extension reports a slide only when it changes. Participants who
  are already connected hear about it over PubSub. Anyone who arrives later
  asks this module instead.

  A slide belongs to the connection that reported it. When that connection
  closes, the slide is forgotten, so its last number is never given to
  someone who joins later. If another connection has reported
  a slide for the same Talk since, the newer one stays.

  The numbers live in memory only. After a restart every Talk is back to 0, the
  value for "no slide number available", until the extension reports a slide.

  The Poll whose title matched the slide, if any, is kept with it, so that a
  Session started while a Poll slide is showing can open the Poll.

  Writes go through the GenServer. Reads go straight to its ETS table, so
  many Participants joining at once never queue behind one process.
  """
  use GenServer

  @table __MODULE__

  def start_link(_opts \\ []), do: GenServer.start_link(__MODULE__, [], name: __MODULE__)

  @doc """
  Records that a Talk is showing `slide`, as reported by the connection `pid`.
  `poll_id` is the Poll the slide matches, or nil.
  """
  @spec put(integer(), non_neg_integer(), pid(), integer() | nil) :: :ok
  def put(talk_id, slide, pid \\ self(), poll_id \\ nil),
    do: GenServer.call(__MODULE__, {:put, talk_id, slide, pid, poll_id})

  @doc "The slide a Talk is showing, or 0 if no slide number is available."
  @spec get(integer()) :: non_neg_integer()
  def get(talk_id) do
    {slide, _poll_id} = get_with_poll(talk_id)
    slide
  end

  @doc "The slide a Talk is showing, as in `get/1`, and the id of the Poll it matches, or nil."
  @spec get_with_poll(integer()) :: {non_neg_integer(), integer() | nil}
  def get_with_poll(talk_id) do
    case :ets.lookup(@table, talk_id) do
      [{^talk_id, slide, _pid, poll_id}] -> {slide, poll_id}
      [] -> {0, nil}
    end
  end

  # The table holds `{talk_id, slide, pid, poll_id}`. The state is the set of pids being
  # monitored, so a connection that reports many slides is monitored only once.
  @impl true
  def init(_) do
    :ets.new(@table, [:named_table, :protected, read_concurrency: true])
    {:ok, MapSet.new()}
  end

  @impl true
  def handle_call({:put, talk_id, slide, pid, poll_id}, _from, monitored) do
    if pid not in monitored, do: Process.monitor(pid)
    :ets.insert(@table, {talk_id, slide, pid, poll_id})
    {:reply, :ok, MapSet.put(monitored, pid)}
  end

  # Matching on the pid leaves alone any slide a newer connection has reported.
  @impl true
  def handle_info({:DOWN, _ref, :process, pid, _reason}, monitored) do
    :ets.match_delete(@table, {:_, :_, pid, :_})
    {:noreply, MapSet.delete(monitored, pid)}
  end

  # Ignore anything else. Without this clause a stray message would crash the
  # server and lose every Talk's slide.
  def handle_info(_message, monitored), do: {:noreply, monitored}
end
