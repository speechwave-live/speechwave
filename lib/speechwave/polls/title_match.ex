defmodule Speechwave.Polls.TitleMatch do
  @moduledoc """
  The rule for when two Poll titles count as the same.

  The Chrome extension uses the same rule in the browser to find a Poll's
  slide, and the server uses it to stop two Polls in one Talk sharing a title.
  Each keeps its own copy, tested against the same examples
  (`test/support/fixtures/poll_title_examples.json`), so every step here has to
  be something JavaScript can do identically.

  Keys are stored in `polls.title_key`. If the rule changes, the stored keys
  have to be recalculated in a migration.
  """

  # Written out because `\s` covers slightly different characters in Elixir and
  # JavaScript.
  @whitespace ~r/[\x{09}-\x{0D}\x{20}\x{85}\x{A0}\x{1680}\x{2000}-\x{200A}\x{2028}\x{2029}\x{202F}\x{205F}\x{3000}\x{FEFF}]/u

  @single_quotes ~r/[‘’‚‛]/u
  @double_quotes ~r/[“”„‟]/u

  # A fixed list. Unicode's "other punctuation" class includes # and %, which
  # would make "Do you use C#?" and "Do you use C?" the same title.
  @closing_punctuation ~r/[?!.:…？！。．：؟۔।։።፧။។]+$/u

  @doc """
  Reduces a title to what is compared: two titles match when their keys are equal.

  The key is empty if the title has nothing but whitespace and closing
  punctuation.
  """
  def key(title) when is_binary(title) do
    title
    |> String.replace(@whitespace, "")
    |> String.normalize(:nfc)
    |> fold_case()
    |> String.normalize(:nfc)
    |> String.replace(@single_quotes, "'")
    |> String.replace(@double_quotes, "\"")
    |> String.replace(@closing_punctuation, "")
  end

  # Lowercase, then uppercase. Lowercase alone would keep ß apart from SS, and
  # a Greek sigma at the end of a word apart from one in the middle.
  defp fold_case(text), do: text |> String.downcase() |> String.upcase()
end
