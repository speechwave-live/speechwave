defmodule SpeechwaveWeb.E2E.PollsTest do
  @moduledoc """
  The Polls page in a real browser: what only a browser can show, such as
  typing surviving the page's updates. Run with `mix test.browser`.
  """
  use SpeechwaveWeb.E2ECase

  import Speechwave.TalksFixtures

  test "create a poll with answers, then delete it", %{conn: conn} do
    user = user_fixture()
    talk = talk_fixture(user)

    conn
    |> sign_in_as(user)
    |> visit("/talks/#{talk.id}/polls")
    |> assert_has("#no-polls")
    |> click_button("#add-poll", "Add a poll")
    |> type("#poll_title", "Ready to start?")
    |> click("#fewer-options")
    |> click("#poll-provide-answers")
    |> type("#poll_options_0_text", "Yes")
    |> type("#poll_options_1_text", "No")
    |> click_button("Save poll")
    |> assert_has("#poll-options-error", text: "1 of 3 answers are blank")
    |> type("#poll_options_2_text", "Maybe")
    |> click("#move-answer-up-2")
    |> click_button("Save poll")
    |> refute_has("#poll-form")
    |> assert_has("#polls li:nth-child(2)", text: "Maybe")
    |> assert_has("#polls li:nth-child(3)", text: "No")
    |> refute_has("#no-polls")
    |> with_dialog(fn _ -> :accept end, &click(&1, "[id^=delete-poll-]"))
    |> assert_has("#no-polls")
  end
end
