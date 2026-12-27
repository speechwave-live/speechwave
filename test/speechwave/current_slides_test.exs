defmodule Speechwave.CurrentSlidesTest do
  # Not async: the table is shared with the running application. Talk ids here
  # are negative, so they can't match a real Talk's.
  use ExUnit.Case

  alias Speechwave.CurrentSlides

  defp unique_talk_id, do: -System.unique_integer([:positive])

  # A throwaway process standing in for an extension's channel.
  defp conn_pid, do: spawn(fn -> receive do: (:stop -> :ok) end)

  # Ends a connection and waits until the server has handled its :DOWN.
  defp end_conn(pid) do
    ref = Process.monitor(pid)
    send(pid, :stop)
    assert_receive {:DOWN, ^ref, :process, ^pid, _}
    :sys.get_state(CurrentSlides)
  end

  test "a Talk with no reported slide is on 0" do
    assert CurrentSlides.get(unique_talk_id()) == 0
  end

  # The extension reconnects before the server notices the old socket is dead.
  test "an old connection closing keeps the slide a newer one has reported" do
    talk_id = unique_talk_id()
    old = conn_pid()
    CurrentSlides.put(talk_id, 3, old)
    CurrentSlides.put(talk_id, 4, conn_pid())

    end_conn(old)

    assert CurrentSlides.get(talk_id) == 4
  end

  test "a superseded connection that reports again owns the slide until it closes" do
    talk_id = unique_talk_id()
    first = conn_pid()
    CurrentSlides.put(talk_id, 3, first)
    CurrentSlides.put(talk_id, 4, conn_pid())
    CurrentSlides.put(talk_id, 5, first)
    assert CurrentSlides.get(talk_id) == 5

    end_conn(first)

    assert CurrentSlides.get(talk_id) == 0
  end
end
