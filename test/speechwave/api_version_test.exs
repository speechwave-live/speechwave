defmodule Speechwave.ApiVersionTest do
  use ExUnit.Case, async: true

  alias Speechwave.ApiVersion

  test "a missing version is the default, version 1" do
    assert ApiVersion.default() == 1
    assert ApiVersion.fetch(%{}) == {:ok, 1}
  end

  test "only supported integer versions validate" do
    assert ApiVersion.fetch(%{"api_version" => 1}) == {:ok, 1}

    for bad <- [0, 2, -1, "1", 1.0, nil] do
      assert ApiVersion.fetch(%{"api_version" => bad}) == {:error, {:unsupported, bad}}
    end
  end
end
