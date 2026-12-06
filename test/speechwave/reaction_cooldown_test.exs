defmodule Speechwave.ReactionCooldownTest do
  use ExUnit.Case, async: false

  alias Speechwave.ReactionCooldown

  setup do
    :ets.delete_all_objects(:reaction_cooldown)
    :ok
  end

  test "allows first reaction from a connection" do
    assert ReactionCooldown.allow?("connection-1") == true
  end

  test "blocks second reaction within the cooldown" do
    assert ReactionCooldown.allow?("connection-2") == true
    assert ReactionCooldown.allow?("connection-2") == false
  end

  test "allows reactions from different connections independently" do
    assert ReactionCooldown.allow?("connection-a") == true
    assert ReactionCooldown.allow?("connection-b") == true
  end

  test "allows reaction after cooldown expires" do
    assert ReactionCooldown.allow?("connection-3") == true
    # Backdate the ETS entry to simulate expired cooldown
    now = System.monotonic_time(:millisecond)
    :ets.insert(:reaction_cooldown, {"connection-3", now - 6_000})
    assert ReactionCooldown.allow?("connection-3") == true
  end
end
