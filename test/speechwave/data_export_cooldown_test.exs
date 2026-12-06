defmodule Speechwave.DataExportCooldownTest do
  use ExUnit.Case, async: false

  alias Speechwave.DataExportCooldown

  @moduletag :capture_log

  setup do
    :ets.delete_all_objects(:data_export_cooldown)
    :ok
  end

  test "allows the first claim for a user" do
    assert DataExportCooldown.claim(1) == :ok
  end

  test "blocks a second claim within the cooldown and reports seconds to wait" do
    assert DataExportCooldown.claim(1) == :ok
    assert {:error, secs} = DataExportCooldown.claim(1)
    assert secs in 1..300
  end

  test "does not block a different user" do
    assert DataExportCooldown.claim(1) == :ok
    assert DataExportCooldown.claim(2) == :ok
  end

  test "release lets the user claim again" do
    assert DataExportCooldown.claim(1) == :ok
    assert DataExportCooldown.release(1) == :ok
    assert DataExportCooldown.claim(1) == :ok
  end

  test "allows a claim once the cooldown has elapsed" do
    now = System.monotonic_time(:millisecond)
    :ets.insert(:data_export_cooldown, {1, now - 301_000})

    assert DataExportCooldown.claim(1) == :ok
    assert {:error, _} = DataExportCooldown.claim(1)
  end
end
