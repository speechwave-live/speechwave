defmodule Speechwave.ApiVersionTest do
  use ExUnit.Case, async: true

  alias Speechwave.ApiVersion

  test "a missing version is the default, version 1" do
    assert ApiVersion.default() == 1
    assert ApiVersion.fetch(%{}) == {:ok, 1}
  end

  test "only supported integer versions validate" do
    assert ApiVersion.fetch(%{"api_version" => 1}) == {:ok, 1}

    for bad <- [0, 3, -1, "1", 1.0, nil] do
      assert ApiVersion.fetch(%{"api_version" => bad}) == {:error, {:unsupported, bad}}
    end
  end

  test "every canonical refusal reason has a version 1 translation" do
    for reason <- ApiVersion.refusal_reasons() do
      assert is_binary(ApiVersion.refusal_reason(reason, 1))
    end
  end

  test "version 1 translates the renamed reasons to their old names" do
    assert ApiVersion.refusal_reason("connection_limit_reached", 1) == "capacity_reached"

    assert ApiVersion.refusal_reason("monthly_session_limit_reached", 1) ==
             "session_limit_reached"
  end

  test "version 2 speaks the canonical names" do
    for reason <- ApiVersion.refusal_reasons() do
      assert ApiVersion.refusal_reason(reason, 2) == reason
    end
  end

  test "version 2 is accepted" do
    assert ApiVersion.fetch(%{"api_version" => 2}) == {:ok, 2}
  end
end
