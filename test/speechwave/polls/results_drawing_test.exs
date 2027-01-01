defmodule Speechwave.Polls.ResultsDrawingTest do
  use ExUnit.Case, async: true

  alias Speechwave.Polls.Poll
  alias Speechwave.Polls.PollOption
  alias Speechwave.Polls.ResultsDrawing

  # Ids that differ from the positions, so that mixing them up would show.
  defp poll(texts, title) do
    options =
      for {text, position} <- Enum.with_index(texts),
          do: %PollOption{id: 100 - position, position: position, text: text}

    %Poll{title: title, options: options}
  end

  # `counts` are in the order of the options.
  defp draw(texts, counts, opts \\ []) do
    poll = poll(texts, opts[:title] || "Ready?")
    votes = poll.options |> Enum.map(& &1.id) |> Enum.zip(counts) |> Map.new()
    ResultsDrawing.draw(poll, votes, opts[:aspect])
  end

  # The parser is strict, so this also checks that the drawing is valid XML. An
  # <img> shows nothing at all if it isn't.
  defp parse(%{image: "data:image/svg+xml;base64," <> encoded}) do
    bytes = encoded |> Base.decode64!() |> :binary.bin_to_list()
    {svg, []} = :xmerl_scan.string(bytes, quiet: true)
    svg
  end

  defp find(node, xpath), do: :xmerl_xpath.string(String.to_charlist(xpath), node)
  defp attr(node, name), do: node |> string("string(@#{name})")
  defp text(node, xpath), do: string(node, "string(#{xpath})")

  defp string(node, xpath) do
    {:xmlObj, :string, value} = find(node, xpath)
    to_string(value)
  end

  defp number(node, name), do: node |> attr(name) |> Float.parse() |> elem(0)

  defp rows(drawing), do: drawing |> parse() |> find("//g[@class='option']")
  defp letters(drawing), do: for(row <- rows(drawing), do: text(row, "text[@class='letter']"))

  defp percentages(drawing),
    do: for(row <- rows(drawing), do: text(row, "text[@class='percent']"))

  # Each option's answer as a list of its lines.
  defp answers(drawing) do
    for row <- rows(drawing),
        do: for(line <- find(row, "text[@class='answer']"), do: text(line, "."))
  end

  defp bar_widths(drawing) do
    for row <- rows(drawing), [bar] = find(row, "rect[@class='bar']"), do: number(bar, "width")
  end

  defp leading(drawing) do
    for row <- rows(drawing),
        attr(row, "font-weight") == "bold",
        do: text(row, "text[@class='letter']")
  end

  describe "the rows" do
    test "show each option's letter, answer, bar and percentage in the Speaker's order" do
      drawing = draw(["Yes", "No", "Maybe"], [1, 4, 3])

      assert letters(drawing) == ["A", "B", "C"]
      assert answers(drawing) == [["Yes"], ["No"], ["Maybe"]]
      assert percentages(drawing) == ["13%", "50%", "38%"]

      [a, b, c] = bar_widths(drawing)
      assert_in_delta b / a, 4, 0.05
      assert_in_delta c / a, 3, 0.05
    end

    test "have no answers if the Speaker typed none" do
      drawing = draw([nil, nil], [1, 1])
      assert letters(drawing) == ["A", "B"]
      assert answers(drawing) == [[], []]
    end

    test "stay at 0% for options without Votes" do
      drawing = draw([nil, nil, nil], [3])
      assert percentages(drawing) == ["100%", "0%", "0%"]
      assert [_, +0.0, +0.0] = bar_widths(drawing)
    end

    test "draw the leading option bold and in a stronger color" do
      drawing = draw(["Yes", "No", "Maybe"], [1, 4, 3])
      assert leading(drawing) == ["B"]

      [a, b, c] = for row <- rows(drawing), do: text(row, "rect[@class='bar']/@fill")
      assert a == c
      refute a == b
    end

    test "highlight all tied leaders" do
      assert leading(draw([nil, nil, nil], [2, 1, 2])) == ["A", "C"]
      assert leading(draw([nil, nil], [0, 0])) == []
    end
  end

  test "the total appears once, at the bottom left" do
    for {counts, total} <- [{[30, 11], "41 votes"}, {[0, 1], "1 vote"}] do
      svg = parse(draw(["Yes", "No"], counts))
      assert [footer] = find(svg, "//text[contains(., 'vote')]")
      assert text(footer, ".") == total
      assert number(footer, "x") < number(svg, "width") / 4

      for label <- find(svg, "//g//text"), do: assert(number(label, "y") < number(footer, "y"))
    end
  end

  describe "a long answer" do
    test "wraps onto two lines between words" do
      answer = "PostgreSQL, because it works"
      [[first, second], ["No"]] = answers(draw([answer, "No"], [1, 1]))
      assert first <> " " <> second == answer
    end

    test "ends with … if it doesn't fit on two lines" do
      answer =
        "Whatever the cloud provider's managed service happens to be this year, or the last"

      [[first, second], _] = answers(draw([answer, "No"], [1, 1]))
      assert String.ends_with?(second, "…")
      assert String.starts_with?(answer, first <> " " <> String.trim_trailing(second, "…"))
    end

    test "is broken inside a word only if the word is longer than a line" do
      [[first, second], [wide_first | _]] =
        answers(draw([String.duplicate("n", 100), String.duplicate("界", 30)], [1, 1]))

      assert first =~ ~r/^n+$/
      assert second =~ ~r/^n+…$/
      # Wide characters get fewer to a line than narrow ones.
      assert String.length(wide_first) < String.length(first)
    end

    test "is never cut inside an emoji made of several codepoints" do
      [[first, second], _] = answers(draw([String.duplicate("👩‍💻", 100), "No"], [1, 1]))
      assert String.replace(first <> second, "👩‍💻", "") == "…"
    end
  end

  test "typed text is escaped" do
    title = ~s(Is <b> & "b" 'fine'?)
    answers = [~s(<script>), ~s(Q&A &lt;), ~s("It's")]
    drawing = draw(answers, [1, 1, 1], title: title)

    assert answers(drawing) == Enum.map(answers, &[&1])
    assert drawing |> parse() |> text("/svg/title") == title
  end

  test "characters that aren't allowed in XML don't break the drawing" do
    # Text copied from a slide can contain a vertical tab as its line break.
    drawing = draw(["Yes\vplease", "No\x01"], [1, 1], title: "Ready\vto go?")
    assert answers(drawing) == [["Yes please"], ["No"]]
  end

  describe "the slide's shape" do
    test "decides the shape of the drawing" do
      for aspect <- [16 / 9, 4 / 3] do
        drawing = draw(["Yes", "No"], [1, 2], aspect: aspect)
        assert_in_delta shape(drawing), aspect, 0.01
      end
    end

    test "is 16:9 if it is missing or makes no sense" do
      for aspect <- [nil, 0, -1.5, 0.001, 1.0e300, "1.33", %{}] do
        assert_in_delta shape(draw([nil, nil], [1, 2], aspect: aspect)), 16 / 9, 0.01
      end
    end

    test "never pushes anything outside the drawing or onto the next row" do
      long = String.duplicate("Something long ", 7)

      for aspect <- [16 / 9, 4 / 3], count <- 2..8 do
        svg = parse(draw(List.duplicate(long, count), [1], aspect: aspect))

        ys = for label <- find(svg, "//g/text[@class='answer']"), do: number(label, "y")
        assert ys == Enum.sort(ys)
        assert List.last(ys) < number(hd(find(svg, "//text[@class='total']")), "y")
        assert number(hd(find(svg, "//text[@class='total']")), "y") < number(svg, "height")

        for track <- find(svg, "//rect[@class='track']") do
          assert number(track, "width") > number(svg, "width") / 5
          assert number(track, "x") + number(track, "width") < number(svg, "width")
        end
      end
    end
  end

  # The shape of the slide that the drawing would fit without being stretched.
  defp shape(drawing) do
    svg = parse(drawing)
    number(svg, "width") / drawing.width / (number(svg, "height") / drawing.height)
  end

  test "covers the slide below its title" do
    assert %{left: 6, top: 23, width: 88, height: 72} = draw([nil, nil], [1, 1])
  end

  test "comes with a text description of the results" do
    assert draw(["Yes", "No & never"], [1, 2], title: "Ready <now>?").description ==
             ~s(Poll results for "Ready <now>?": A 33% \(Yes\), B 67% \(No & never\). 3 votes.)

    assert draw([nil, nil], [1]).description ==
             ~s(Poll results for "Ready?": A 100%, B 0%. 1 vote.)
  end
end
