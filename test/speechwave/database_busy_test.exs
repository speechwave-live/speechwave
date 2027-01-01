defmodule Speechwave.DatabaseBusyTest do
  use ExUnit.Case, async: true

  alias Speechwave.DatabaseBusy

  describe "busy_error?/1" do
    test "is true for a pool checkout timeout" do
      assert DatabaseBusy.busy_error?(%DBConnection.ConnectionError{message: "queue timeout"})
    end

    test "is true when a transaction can't start because another writer holds the lock" do
      assert DatabaseBusy.busy_error?(%Exqlite.Error{
               message: "database is locked",
               statement: "BEGIN IMMEDIATE TRANSACTION"
             })
    end

    test "is true for SQLite reporting the database busy (another writer holds the lock)" do
      assert DatabaseBusy.busy_error?(%Exqlite.Error{
               message: "Database busy",
               statement: "INSERT"
             })
    end

    test "is false for other SQLite errors, which are real bugs" do
      refute DatabaseBusy.busy_error?(%Exqlite.Error{message: "NOT NULL constraint failed"})
    end

    test "is false for unrelated exceptions" do
      refute DatabaseBusy.busy_error?(%ArgumentError{message: "nope"})
    end
  end

  test "rescue_busy/2 lets a real bug through" do
    assert_raise Exqlite.Error, fn ->
      DatabaseBusy.rescue_busy("nothing saved", fn ->
        raise Exqlite.Error, message: "NOT NULL constraint failed"
      end)
    end
  end
end
