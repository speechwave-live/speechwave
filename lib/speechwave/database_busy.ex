defmodule Speechwave.DatabaseBusy do
  @moduledoc """
  Keeps a busy database from crashing a live page or the Chrome extension's
  connection.

  Under load there are two ways a query can fail to run in time, and Ecto
  *raises* in both instead of returning an error tuple:

    * every pooled connection is in use, and waiting for one times out
      (`DBConnection.ConnectionError`);
    * SQLite allows one writer at a time, and another connection held the
      write lock for longer than SQLite's busy timeout (`Exqlite.Error` with
      "Database busy", or "database is locked" when it was a transaction that
      couldn't start or commit). Both were reproduced in the release image.
  """

  require Logger

  @doc """
  Runs `fun` and returns its result, or `{:error, :db_busy}` if the database was
  too busy. Any other exception, a real bug, is re-raised.

  `failure` says what didn't happen, for the log: "reaction not recorded". The
  log line adds only the first line of the exception, so that no SQL or
  Participant data is logged.
  """
  def rescue_busy(failure, fun) do
    fun.()
  rescue
    error in [DBConnection.ConnectionError, Exqlite.Error] ->
      if busy_error?(error) do
        first_line = error |> Exception.message() |> String.split("\n") |> hd()
        Logger.warning("#{failure}, database busy: #{first_line}")
        {:error, :db_busy}
      else
        reraise error, __STACKTRACE__
      end
  end

  @doc false
  # True for the two "database too busy" failures described above, false for
  # everything else.
  def busy_error?(%DBConnection.ConnectionError{}), do: true
  def busy_error?(%Exqlite.Error{message: "Database busy" <> _}), do: true
  def busy_error?(%Exqlite.Error{message: "database is locked" <> _}), do: true
  def busy_error?(_other), do: false
end
