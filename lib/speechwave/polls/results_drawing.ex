defmodule Speechwave.Polls.ResultsDrawing do
  @moduledoc """
  Draws a Poll's results as an SVG image: the Poll results overlay, which is
  also shown as a preview on the Polls page (see ADR-0012).

  The image is shown in an `<img>`, so it has to bring everything with it and
  can only use fonts that are on the viewer's computer.

  SVG doesn't wrap text, so that is done here. The real width of a text is only
  known in the browser. The widths used here are those of bold Arial, or a
  generous guess for characters it doesn't have.
  """
  alias Speechwave.Polls

  # Where the drawing goes, as percentages of the slide. It starts below a title
  # of one or two lines.
  @left 6
  @top 23
  @width 88
  @height 72

  # The units of the drawing are thousandths of the slide's height, so that text
  # has the same size on a 16:9 and a 4:3 slide.
  @drawing_height 720

  @default_aspect 16 / 9
  # Anything outside this range is taken for a mistake, not a slide.
  @narrowest 0.4
  @widest 4

  @background "#14161c"
  @outline "#c9ccd4"
  @text_color "#ffffff"
  @footer_color "#c4c8d2"
  @track_color "#343946"
  @bar_color "#8d96aa"
  @leading_color "#ffc83d"

  # The height of a capital in Arial is 0.72 of the font size. Text moved down
  # by half of that is centered on a line.
  @center_shift 0.36
  @line_height 1.08

  @doc """
  Draws the results of a Poll, or of a Session's copy of one.

  `votes` maps an option's id to its number of Votes. Options without any can be
  left out. `slide_aspect` is the slide's width divided by its height. If it is
  missing or makes no sense, the slide is taken to be 16:9.

  Without any Votes, every option is at 0%. Nothing should be shown on a slide
  then, which is up to the caller.

  Returns the image as a `data:` address, its place on the slide in percent, and
  a description of the results for people who can't see them.
  """
  def draw(%{title: title, options: options}, votes, slide_aspect \\ nil) do
    title = clean(title)
    counts = Enum.map(options, &Map.get(votes, &1.id, 0))
    total = Enum.sum(counts)
    rows = rows(options, counts, total)

    %{
      image: "data:image/svg+xml;base64," <> Base.encode64(svg(title, rows, total, slide_aspect)),
      left: @left,
      top: @top,
      width: @width,
      height: @height,
      description: description(title, rows, total)
    }
  end

  defp rows(options, counts, total) do
    most = Enum.max(counts)

    for {option, count} <- Enum.zip(options, counts) do
      %{
        letter: Polls.letter(option.position),
        answer: clean(option.text || ""),
        share: if(total > 0, do: count / total, else: 0.0),
        leading?: count > 0 and count == most
      }
    end
  end

  defp percent(row), do: "#{round(row.share * 100)}%"

  defp total_label(1), do: "1 vote"
  defp total_label(total), do: "#{total} votes"

  defp description(title, rows, total) do
    results =
      Enum.map_join(rows, ", ", fn row ->
        answer = if row.answer == "", do: "", else: " (#{row.answer})"
        "#{row.letter} #{percent(row)}#{answer}"
      end)

    ~s(Poll results for "#{title}": #{results}. #{total_label(total)}.)
  end

  defp svg(title, rows, total, slide_aspect) do
    height = @drawing_height
    width = round(@width / @height * height * aspect(slide_aspect))
    layout = layout(width, height, rows)

    """
    <svg xmlns="http://www.w3.org/2000/svg" width="#{width}" height="#{height}" \
    viewBox="0 0 #{width} #{height}" font-family="Arial, Helvetica, sans-serif" fill="#{@text_color}">
    <title>#{escape(title)}</title>
    <rect x="2" y="2" width="#{width - 4}" height="#{height - 4}" rx="22" \
    fill="#{@background}" stroke="#{@outline}" stroke-width="4"/>
    #{rows |> Enum.with_index() |> Enum.map_join("\n", fn {row, i} -> row(row, i, layout) end)}
    <text class="total" x="#{layout.left}" y="#{num(height * 0.945)}" \
    font-size="#{num(min(height * 0.082, width * 0.05))}" fill="#{@footer_color}">#{total_label(total)}</text>
    </svg>
    """
  end

  defp aspect(aspect) when is_number(aspect) and aspect >= @narrowest and aspect <= @widest,
    do: aspect

  defp aspect(_missing_or_nonsense), do: @default_aspect

  # The rows share 81% of the height, between a margin and the total. Text gets
  # smaller as rows are added, and on narrow slides.
  defp layout(width, height, rows) do
    row_height = height * 0.81 / length(rows)
    size = Enum.min([row_height * 0.6, height * 0.13, width * 0.07])
    gap = width * 0.025
    left = width * 0.035
    right = width - left

    answer_left = left + size * 1.1 + gap
    answer_width = if Enum.any?(rows, &(&1.answer != "")), do: width * 0.34, else: 0
    track_left = if answer_width > 0, do: answer_left + answer_width + gap, else: answer_left
    # Wide enough for a bold "100%"
    track_right = right - size * 2.6 - gap

    %{
      top: height * 0.04,
      row_height: row_height,
      size: size,
      left: num(left),
      right: num(right),
      letter_center: num(left + size * 0.55),
      answer_left: num(answer_left),
      answer_width: answer_width,
      answer_size: Enum.min([row_height * 0.38, height * 0.09, width * 0.036]),
      track_left: num(track_left),
      track_width: track_right - track_left
    }
  end

  # The answer comes before the track, so that one that is wider than expected
  # goes behind the bar and not over it.
  defp row(row, index, layout) do
    center = layout.top + layout.row_height * (index + 0.5)
    baseline = num(center + layout.size * @center_shift)
    size = num(layout.size)
    track_height = layout.row_height * 0.62

    track =
      ~s(x="#{layout.track_left}" y="#{num(center - track_height / 2)}" ) <>
        ~s(height="#{num(track_height)}" rx="7")

    """
    <g class="option" font-weight="#{if row.leading?, do: "bold", else: "normal"}">
    <text class="letter" x="#{layout.letter_center}" y="#{baseline}" font-size="#{size}" \
    text-anchor="middle">#{row.letter}</text>
    #{answer(row.answer, center, layout)}
    <rect class="track" #{track} width="#{num(layout.track_width)}" fill="#{@track_color}"/>
    <rect class="bar" #{track} width="#{num(layout.track_width * row.share)}" \
    fill="#{if row.leading?, do: @leading_color, else: @bar_color}"/>
    <text class="percent" x="#{layout.right}" y="#{baseline}" font-size="#{size}" \
    text-anchor="end">#{percent(row)}</text>
    </g>\
    """
  end

  defp answer(text, center, %{answer_size: size} = layout) do
    lines = wrap(text, layout.answer_width / size)
    first = center + size * (@center_shift - @line_height * (length(lines) - 1) / 2)

    for {line, index} <- Enum.with_index(lines), into: "" do
      y = num(first + size * @line_height * index)

      ~s(<text class="answer" x="#{layout.answer_left}" y="#{y}" font-size="#{num(size)}">) <>
        escape(line) <> "</text>"
    end
  end

  # Splits a text into at most two lines. `width` is in multiples of the font
  # size. Every answer is measured as if it were bold, so that its line breaks
  # stay the same when it takes the lead.
  defp wrap("", _width), do: []

  defp wrap(text, width) do
    case text |> String.graphemes() |> take_width(width) do
      {_all, []} ->
        [text]

      {fitting, rest} ->
        {first, rest} = break_line(fitting, rest)
        [first, shorten(rest, width)]
    end
  end

  # Breaks at the last space, or inside a word that is longer than the line.
  defp break_line(fitting, [" " | rest]), do: {Enum.join(fitting), rest}

  defp break_line(fitting, rest) do
    case fitting |> Enum.reverse() |> Enum.split_while(&(&1 != " ")) do
      {_word, []} ->
        {Enum.join(fitting), rest}

      {word, [" " | line]} ->
        {line |> Enum.reverse() |> Enum.join(), Enum.reverse(word) ++ rest}
    end
  end

  defp shorten(graphemes, width) do
    case take_width(graphemes, width) do
      {all, []} ->
        Enum.join(all)

      _too_long ->
        {fitting, _rest} = take_width(graphemes, width - char_width("…"))
        String.trim_trailing(Enum.join(fitting)) <> "…"
    end
  end

  defp take_width(graphemes, width, taken \\ [])

  defp take_width([next | rest] = graphemes, width, taken) do
    left = width - char_width(next)

    if left >= 0,
      do: take_width(rest, left, [next | taken]),
      else: {Enum.reverse(taken), graphemes}
  end

  defp take_width([], _width, taken), do: {Enum.reverse(taken), []}

  # An accented letter is as wide as the letter without its accent.
  defp char_width(grapheme) do
    <<codepoint::utf8, _::binary>> = String.normalize(grapheme, :nfd)
    codepoint_width(codepoint)
  end

  # Arial Bold, rounded up to hundredths
  for {width, chars} <- [
        {0.24, ~c"'"},
        {0.28, ~c" ,./\\Iijl|‘’"},
        {0.34, ~c"!()-:;[]ft`"},
        {0.39, ~c"*r{}"},
        {0.48, ~c"\""},
        {0.50, ~c"z“”"},
        {0.56, ~c"#$0123456789J_aceksvxy–"},
        {0.59, ~c"+<=>~^"},
        {0.62, ~c"?FLTZbdghnopqu"},
        {0.67, ~c"EPSVXY"},
        {0.73, ~c"&ABCDHKNRU"},
        {0.78, ~c"GOQw"},
        {0.84, ~c"M"},
        {0.89, ~c"%m"},
        {0.95, ~c"W"},
        {0.98, ~c"@"}
      ] do
    defp codepoint_width(c) when c in unquote(chars), do: unquote(width)
  end

  # Other alphabets, such as Greek, Cyrillic, Arabic and Thai
  defp codepoint_width(c) when c < 0x1100, do: 0.8
  # Emoji
  defp codepoint_width(c) when c in 0x2600..0x27BF or c >= 0x1F000, do: 1.3
  # Chinese, Japanese and Korean, and the "…"
  defp codepoint_width(_other), do: 1.0

  # Puts the text on one line without the characters XML doesn't allow, which
  # would keep the whole image from showing.
  defp clean(text) do
    text
    |> String.replace(~r/[^\x{20}-\x{D7FF}\x{E000}-\x{FFFD}\x{10000}-\x{10FFFF}]/u, " ")
    |> String.split()
    |> Enum.join(" ")
  end

  defp escape(text), do: Plug.HTML.html_escape(text)

  defp num(number), do: Float.round(number / 1, 1)
end
