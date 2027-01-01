defmodule Speechwave.Polls.TitleMatchTest do
  use ExUnit.Case, async: true

  alias Speechwave.Polls.TitleMatch

  # The Chrome extension keeps a copy of this file and tests its own rule
  # against it. When an example changes here, copy the file there too.
  @examples_path Path.expand("../../support/fixtures/poll_title_examples.json", __DIR__)
  @external_resource @examples_path

  for {example, index} <- @examples_path |> File.read!() |> Jason.decode!() |> Enum.with_index(1) do
    @example example
    @verdict if example["match"], do: "match", else: "no match"

    test "shared example #{index}, #{@verdict}: #{example["why"]}" do
      %{"a" => a, "b" => b, "match" => match?} = @example

      if match?,
        do: assert(TitleMatch.key(a) == TitleMatch.key(b)),
        else: refute(TitleMatch.key(a) == TitleMatch.key(b))
    end
  end
end
