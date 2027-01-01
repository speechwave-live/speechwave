defmodule Speechwave.PlansTest do
  use ExUnit.Case, async: true

  alias Speechwave.Plans

  describe "limit/2 — free plan" do
    test "participant_limit is 15" do
      assert Plans.limit(:participant_limit, :free) == 15
    end

    test "full_sessions_per_month is 50" do
      assert Plans.limit(:full_sessions_per_month, :free) == 50
    end

    test "polls_per_talk is 5" do
      assert Plans.limit(:polls_per_talk, :free) == 5
    end
  end

  describe "limit/2 — pro plan" do
    test "participant_limit is unlimited" do
      assert Plans.limit(:participant_limit, :pro) == :unlimited
    end

    test "full_sessions_per_month is unlimited" do
      assert Plans.limit(:full_sessions_per_month, :pro) == :unlimited
    end

    test "polls_per_talk is unlimited" do
      assert Plans.limit(:polls_per_talk, :pro) == :unlimited
    end
  end

  describe "limit/2 — enterprise plan" do
    test "inherits pro participant_limit" do
      assert Plans.limit(:participant_limit, :enterprise) == Plans.limit(:participant_limit, :pro)
    end

    test "inherits pro full_sessions_per_month" do
      assert Plans.limit(:full_sessions_per_month, :enterprise) ==
               Plans.limit(:full_sessions_per_month, :pro)
    end

    test "inherits pro polls_per_talk" do
      assert Plans.limit(:polls_per_talk, :enterprise) == :unlimited
    end
  end

  describe "check/3" do
    test "returns :ok when count is below the free limit" do
      assert Plans.check(:participant_limit, :free, 14) == :ok
    end

    test "returns {:error, :limit_reached} when count equals the free limit" do
      assert Plans.check(:participant_limit, :free, 15) == {:error, :limit_reached}
    end

    test "returns {:error, :limit_reached} when count exceeds the free limit" do
      assert Plans.check(:participant_limit, :free, 16) == {:error, :limit_reached}
    end

    test "returns :ok for pro plan regardless of count" do
      assert Plans.check(:participant_limit, :pro, 1_000_000) == :ok
    end

    test "returns :ok for enterprise plan regardless of count" do
      assert Plans.check(:participant_limit, :enterprise, 1_000_000) == :ok
    end

    test "returns :ok for full_sessions_per_month when under free limit" do
      assert Plans.check(:full_sessions_per_month, :free, 49) == :ok
    end

    test "returns {:error, :limit_reached} for full_sessions_per_month at free limit" do
      assert Plans.check(:full_sessions_per_month, :free, 50) == {:error, :limit_reached}
    end
  end
end
