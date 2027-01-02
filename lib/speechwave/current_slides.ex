defmodule Speechwave.CurrentSlides do
  @moduledoc """
  Remembers which slide each Talk is showing, so a Participant who joins
  mid-slide, or whose page reconnects, starts on the right slide.

  The Chrome extension reports a slide only when it changes. Participants who
  are already connected hear about it over PubSub. Anyone who arrives later
  asks this module instead.

  A slide belongs to the connection that reported it, and is forgotten after that
  connection closes. If another connection has reported a slide for the same Talk
  since, the newer one stays.

  The numbers live in memory only. After a restart every Talk is back to 0, the
  value for "no slide number available", until the extension reports a slide.

  Two things are kept for each Talk, because they are forgotten at different
  times:

    * the slide for Reactions, from `get/1`. It is forgotten as soon as the
      connection closes or a Session is stopped, so that later Reactions don't
      get a stale number.
    * the last report, from `get_report/1`, which decides which Poll is open. It
      includes the Poll whose title matched the slide, if any. It outlives the
      Session, so that one started from another browser while a Poll slide is
      showing can open the Poll. It is kept for 30 seconds after the connection
      closes, so that a short dropout doesn't close the Poll.

  Writes go through the GenServer. Reads go straight to its ETS table, so
  many Participants joining at once never queue behind one process.
  """
  use GenServer

  alias Speechwave.Polls

  @table __MODULE__

  @default_grace_ms 30_000

  def start_link(_opts \\ []), do: GenServer.start_link(__MODULE__, [], name: __MODULE__)

  @doc """
  Records that a Talk is showing `slide`, as reported by the connection `pid`.
  `poll_id` is the Poll the slide matches, or nil.
  """
  @spec put(integer(), non_neg_integer(), pid(), integer() | nil) :: :ok
  def put(talk_id, slide, pid \\ self(), poll_id \\ nil),
    do: GenServer.call(__MODULE__, {:put, talk_id, slide, pid, poll_id})

  @doc """
  Forgets a Talk's slide for Reactions, until the next report. The last report
  itself is kept.
  """
  @spec clear(integer()) :: :ok
  def clear(talk_id), do: GenServer.call(__MODULE__, {:clear, talk_id})

  @doc "The slide to record a Talk's Reactions under, or 0 if no slide number is available."
  @spec get(integer()) :: non_neg_integer()
  def get(talk_id), do: :ets.lookup_element(@table, talk_id, 2, 0)

  @doc """
  The slide last reported for a Talk, and the id of the Poll it matches, or nil.
  The slide is 0 if none is showing.
  """
  @spec get_report(integer()) :: {non_neg_integer(), integer() | nil}
  def get_report(talk_id), do: :ets.lookup_element(@table, talk_id, 3, {0, nil})

  # The table holds `{talk_id, slide_for_reactions, {slide, poll_id}, pid}`. The
  # state is the set of pids being monitored, so a connection that reports many
  # slides is monitored only once.
  @impl true
  def init(_) do
    :ets.new(@table, [:named_table, :protected, read_concurrency: true])
    {:ok, MapSet.new()}
  end

  @impl true
  def handle_call({:put, talk_id, slide, pid, poll_id}, _from, monitored) do
    if pid not in monitored, do: Process.monitor(pid)
    :ets.insert(@table, {talk_id, slide, {slide, poll_id}, pid})
    {:reply, :ok, MapSet.put(monitored, pid)}
  end

  def handle_call({:clear, talk_id}, _from, monitored) do
    :ets.update_element(@table, talk_id, {2, 0})
    {:reply, :ok, monitored}
  end

  @impl true
  def handle_info({:DOWN, _ref, :process, pid, _reason}, monitored) do
    for talk_id <- talks_last_reported_by(pid), do: :ets.update_element(@table, talk_id, {2, 0})

    grace_ms = Application.get_env(:speechwave, :slide_report_grace_ms, @default_grace_ms)
    Process.send_after(self(), {:forget_report, pid}, grace_ms)
    {:noreply, MapSet.delete(monitored, pid)}
  end

  # Without a report there is no open Poll, which `Polls` can tell without
  # reading the database, so this doesn't hold up other Talks' reports.
  def handle_info({:forget_report, pid}, monitored) do
    for talk_id <- talks_last_reported_by(pid) do
      :ets.delete(@table, talk_id)
      Polls.update_open_poll(talk_id)
    end

    {:noreply, monitored}
  end

  # Ignore anything else. Without this clause a stray message would crash the
  # server and lose every Talk's slide.
  def handle_info(_message, monitored), do: {:noreply, monitored}

  # Leaves out any Talk for which a newer connection has reported a slide.
  defp talks_last_reported_by(pid),
    do: @table |> :ets.match({:"$1", :_, :_, pid}) |> List.flatten()
end
