defmodule SpeechwaveWeb.PollsLiveTest do
  use SpeechwaveWeb.ConnCase

  import Phoenix.LiveViewTest
  import Speechwave.AccountsFixtures
  import Speechwave.TalksFixtures

  alias Speechwave.Accounts
  alias Speechwave.Accounts.Scope
  alias Speechwave.Polls

  setup %{conn: conn} do
    user = user_fixture()
    %{conn: sign_in_user(conn, user), user: user, talk: talk_fixture(user)}
  end

  defp open_page(conn, talk) do
    {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}/polls")
    view
  end

  defp open_form(conn, talk) do
    view = open_page(conn, talk)
    view |> element("#add-poll") |> render_click()
    view
  end

  describe "opening the page" do
    test "requires signing in", %{talk: talk} do
      assert {:error, {:redirect, %{to: "/users/sign-in"}}} =
               live(build_conn(), ~p"/talks/#{talk.id}/polls")
    end

    test "is refused for someone else's Talk", %{conn: conn} do
      other_talk = talk_fixture(user_fixture())

      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/talks/#{other_talk.id}/polls") end
    end

    test "always says that Polls need an up-to-date Chrome extension", %{conn: conn, talk: talk} do
      view = open_page(conn, talk)
      text = "Polls need an up-to-date Chrome extension."
      assert has_element?(view, "#polls-extension-note", text)

      view |> element("#add-poll") |> render_click()
      assert has_element?(view, "#polls-extension-note", text)

      view |> form("#poll-form", poll: %{title: "Ready?"}) |> render_submit()
      assert has_element?(view, "#polls-extension-note", text)
    end
  end

  describe "creating a Poll" do
    test "needs only a title, and starts with 4 options", %{conn: conn, talk: talk} do
      view = open_form(conn, talk)
      view |> form("#poll-form", poll: %{title: "Ready to start?"}) |> render_submit()

      refute has_element?(view, "#poll-form")
      assert has_element?(view, "#polls h2", "Ready to start?")
      assert has_element?(view, "#polls", "Letters A to D")

      # Still there on a fresh visit.
      assert conn |> open_page(talk) |> has_element?("#polls h2", "Ready to start?")
    end

    test "offers 2 to 8 options with the − and + buttons", %{conn: conn, talk: talk} do
      view = open_form(conn, talk)
      assert has_element?(view, "#option-count", "4")

      for _ <- 1..2, do: view |> element("#fewer-options") |> render_click()
      assert has_element?(view, "#option-count", "2")
      assert has_element?(view, "#fewer-options[disabled]")

      for _ <- 1..6, do: view |> element("#more-options") |> render_click()
      assert has_element?(view, "#option-count", "8")
      assert has_element?(view, "#more-options[disabled]")

      # A click already on its way when the button was disabled.
      render_click(view, "more_options")
      assert has_element?(view, "#option-count", "8")

      view |> form("#poll-form", poll: %{title: "Eight"}) |> render_submit()
      assert has_element?(view, "#polls", "Letters A to H")
    end

    test "keeps what is typed while the number of options changes", %{conn: conn, talk: talk} do
      view = open_form(conn, talk)
      type(view, %{title: "Ready?"})
      view |> element("#more-options") |> render_click()

      assert has_element?(view, "#poll-form input[value='Ready?']")
    end

    test "asks for the answers only when the Speaker wants to provide them", ctx do
      view = open_form(ctx.conn, ctx.talk)

      refute has_element?(view, "#poll-form input[type=checkbox][checked]")
      refute has_element?(view, "#poll-answers")
      assert has_element?(view, "#poll-form", "Provide the answers too")

      assert has_element?(
               view,
               "#poll-form",
               "Phones and results show them. This helps people who can't see your slide."
             )

      type(view, %{provide_answers: "true"})
      assert length(answers(view)) == 4
    end

    test "saves the typed answers in order", %{conn: conn, talk: talk} do
      view = open_form_with_answers(conn, talk, ["Yes", "No", "Not <sure> & \"maybe\"", "Later"])
      save(view)

      assert listed_answers(view) == [
               {"A", "Yes"},
               {"B", "No"},
               {"C", "Not <sure> & \"maybe\""},
               {"D", "Later"}
             ]

      assert listed_answers(open_page(conn, talk)) == listed_answers(view)
    end

    test "moves answers up and down, and removes them", %{conn: conn, talk: talk} do
      view = open_form_with_answers(conn, talk, ["One", "Two", "Three", "Four"])

      view |> element("#move-answer-up-2") |> render_click()
      assert answers(view) == ["One", "Three", "Two", "Four"]

      view |> element("#move-answer-down-0") |> render_click()
      assert answers(view) == ["Three", "One", "Two", "Four"]

      assert has_element?(view, "#move-answer-up-2[disabled]")
      assert has_element?(view, "#move-answer-down-3[disabled]")

      view |> element("#remove-answer-0") |> render_click()
      assert answers(view) == ["Three", "Two", "Four"]
      assert has_element?(view, "#option-count", "3")

      view |> element("#remove-answer-2") |> render_click()
      assert has_element?(view, "#remove-answer-1[disabled]")

      save(view)
      assert listed_answers(view) == [{"A", "Two"}, {"B", "Four"}]
    end

    test "keeps moves and removals when the browser saves before hearing about them", ctx do
      view = open_form_with_answers(ctx.conn, ctx.talk, ["One", "Two", "Three", "Four"])
      sent_too_early = answer_params(["One", "Two", "Three", "Four!"])

      view |> element("#remove-answer-1") |> render_click()
      view |> element("#move-answer-up-3") |> render_click()

      render_submit(view, "save", %{
        "poll" => %{
          "title" => "Ready?",
          "provide_answers" => "true",
          "answers" => Map.new(sent_too_early, fn {key, text} -> {to_string(key), text} end)
        }
      })

      assert listed_answers(view) == [{"A", "One"}, {"B", "Four!"}, {"C", "Three"}]
    end

    test "refuses a partly filled list of answers until it is completed or cleared", ctx do
      view = open_form_with_answers(ctx.conn, ctx.talk, ["Yes", "  ", "No", ""])
      save(view)

      assert has_element?(
               view,
               "#poll-options-error",
               "2 of 4 answers are blank. Fill in every answer, or clear them all to use letters only."
             )

      assert ctx.conn |> open_page(ctx.talk) |> listed_titles() == []

      type(view, %{answers: answer_params(["", "", "", ""])})
      save(view)
      assert has_element?(view, "#polls", "Letters A to D")
    end

    test "ignores typed answers once the Speaker chooses not to provide them", ctx do
      view = open_form_with_answers(ctx.conn, ctx.talk, ["Yes", "No", "", ""])
      type(view, %{provide_answers: "false"})
      save(view)

      assert has_element?(view, "#polls", "Letters A to D")
      refute has_element?(view, "#polls", "Yes")
    end

    test "needs a title with something to match", %{conn: conn, talk: talk} do
      view = open_form(conn, talk)

      for {title, error} <- [
            {"", "can't be blank"},
            {"   ", "can't be blank"},
            {"?!", "needs more than punctuation"}
          ] do
        view |> form("#poll-form", poll: %{title: title}) |> render_submit()
        assert has_element?(view, "#poll-form", error)
      end
    end

    test "allows 200 characters in a title and 100 in an answer, and no more", ctx do
      view = open_form_with_answers(ctx.conn, ctx.talk, ["Yes", "No", "Maybe", "Later"])

      type(view, %{title: String.duplicate("é", 201)})
      save(view)
      assert has_element?(view, "#poll-form", "should be at most 200 character(s)")

      type(view, %{
        title: String.duplicate("é", 200),
        answers: answer_params([String.duplicate("ü", 101), "No", "Maybe", "Later"])
      })

      save(view)
      assert has_element?(view, "#poll-answers", "should be at most 100 character(s)")

      type(view, %{answers: answer_params([String.duplicate("ü", 100), "No", "Maybe", "Later"])})
      save(view)
      assert listed_titles(view) == [String.duplicate("é", 200)]
    end

    test "counts an emoji made of several codepoints as one character", ctx do
      view = open_form_with_answers(ctx.conn, ctx.talk, ["Yes", "No", "Maybe", "Later"])
      # One visible character, but three codepoints
      emoji = "👩‍💻"
      title = "Who codes? " <> String.duplicate(emoji, 189)

      answers = [String.duplicate(emoji, 100), "No", "Maybe", "Later"]

      type(view, %{title: title, answers: answer_params(answers)})
      save(view)
      assert listed_titles(view) == [title]
    end

    test "refuses a title that matches another Poll in the Talk", %{conn: conn, talk: talk} do
      poll_fixture(talk, %{title: "Every one ready?"})
      view = open_form(conn, talk)
      view |> form("#poll-form", poll: %{title: "everyone READY"}) |> render_submit()

      assert has_element?(
               view,
               "#poll-form",
               "Another poll in this talk has the same title."
             )

      assert listed_titles(view) == ["Every one ready?"]
    end

    test "allows the same title in another Talk", %{conn: conn, user: user, talk: talk} do
      poll_fixture(talk_fixture(user), %{title: "Ready?"})
      view = open_form(conn, talk)
      view |> form("#poll-form", poll: %{title: "Ready?"}) |> render_submit()

      assert listed_titles(view) == ["Ready?"]
    end

    test "can be cancelled", %{conn: conn, talk: talk} do
      view = open_form(conn, talk)
      view |> element("#cancel-poll") |> render_click()

      refute has_element?(view, "#poll-form")
      assert has_element?(view, "#add-poll")
    end
  end

  describe "an empty page" do
    test "shows pictures of a Poll slide and a Results slide", %{conn: conn, talk: talk} do
      view = open_page(conn, talk)
      assert has_element?(view, "#no-polls #example-poll-slide")
      assert has_element?(view, "#no-polls #example-results-slide img[alt]")
    end

    test "loses its pictures when there is a Poll, until the last is deleted", ctx do
      view = open_page(ctx.conn, ctx.talk)
      add_poll(view, "Ready?")
      refute has_element?(view, "#no-polls")

      view |> element("#polls [id^=delete-poll-]") |> render_click()
      assert has_element?(view, "#no-polls")
    end
  end

  describe "the checklist for the two slides" do
    test "appears with a new Poll, and can copy its title", ctx do
      poll_fixture(ctx.talk, %{title: "Older"})
      view = open_page(ctx.conn, ctx.talk)
      refute has_element?(view, "[id^=poll-checklist-]")

      add_poll(view, "Ready?")
      assert has_element?(view, "#poll-checklist-#{poll_id(ctx, "Ready?")}")
      assert has_element?(view, "[id^=poll-checklist-]", "lettered A to D")

      assert has_element?(
               view,
               "[id^=poll-checklist-] [data-clipboard-text='Ready?']",
               "Copy title"
             )

      add_poll(view, "Steady?")
      assert has_element?(view, "#poll-checklist-#{poll_id(ctx, "Steady?")}")
      refute has_element?(view, "#poll-checklist-#{poll_id(ctx, "Ready?")}")

      refute ctx.conn |> open_page(ctx.talk) |> has_element?("[id^=poll-checklist-]")
    end

    test "follows an edit of the new Poll, but doesn't appear for other edits", ctx do
      older = poll_fixture(ctx.talk, %{title: "Older"})
      view = open_edit_form(ctx.conn, ctx.talk, older)
      save(view)
      refute has_element?(view, "[id^=poll-checklist-]")

      add_poll(view, "Redy?")
      view |> element("#edit-poll-#{poll_id(ctx, "Redy?")}") |> render_click()
      view |> form("#poll-form", poll: %{title: "Ready?"}) |> render_submit()
      assert has_element?(view, "[id^=poll-checklist-] [data-clipboard-text='Ready?']")
    end
  end

  describe "the list" do
    test "previews each Poll's results with made-up Votes", %{conn: conn, talk: talk} do
      answers = answers_fixture(talk, ["Yes", "No & never"])
      letters = poll_fixture(talk, %{title: "Letters"})
      view = open_page(conn, talk)

      # The made-up Votes are 9, 24, 5 and 3.
      assert has_element?(view, "#poll-preview-#{answers.id}", "made-up votes")
      assert view |> preview_texts(answers) |> Enum.take(3) == ["A", "Yes", "27%"]
      assert "No & never" in preview_texts(view, answers)
      assert ["A", "22%", "B", "59%", "C", "12%", "D", "7%" | _] = preview_texts(view, letters)

      view |> element("#edit-poll-#{answers.id}") |> render_click()
      type(view, %{answers: %{0 => "Yep"}})
      save(view)
      assert "Yep" in preview_texts(view, answers)
    end

    test "shows this Talk's Polls, oldest first", %{conn: conn, user: user, talk: talk} do
      poll_fixture(talk, %{title: "Zebra"})
      poll_fixture(talk, %{title: "Apple"})
      poll_fixture(talk_fixture(user), %{title: "Elsewhere"})

      view = open_page(conn, talk)
      assert listed_titles(view) == ["Zebra", "Apple"]

      view |> element("#add-poll") |> render_click()
      view |> form("#poll-form", poll: %{title: "Mango"}) |> render_submit()
      assert listed_titles(view) == ["Zebra", "Apple", "Mango"]
    end

    test "has a button to copy each title", %{conn: conn, talk: talk} do
      poll = poll_fixture(talk, %{title: "Ready?"})
      view = open_page(conn, talk)

      assert has_element?(view, "#copy-poll-title-#{poll.id}[data-clipboard-text='Ready?']")

      # What the button's hook sends once the title is on the clipboard.
      render_hook(view, "clipboard_copy", %{"message" => "Poll title copied to clipboard"})
      assert has_element?(view, "#flash-info", "Poll title copied to clipboard")
    end

    test "deletes a Poll, even if another tab already did", %{conn: conn, talk: talk} do
      poll = poll_fixture(talk, %{title: "Old"})
      poll_fixture(talk, %{title: "Kept"})
      view = open_page(conn, talk)
      other_tab = open_page(conn, talk)

      for tab <- [view, other_tab] do
        tab |> element("#delete-poll-#{poll.id}") |> render_click()
        assert listed_titles(tab) == ["Kept"]
      end

      assert conn |> open_page(talk) |> listed_titles() == ["Kept"]
    end

    test "can't be used to delete someone else's Poll", %{conn: conn, talk: talk} do
      other_user = user_fixture()
      other_talk = talk_fixture(other_user)
      poll = poll_fixture(other_talk, %{title: "Not yours"})

      conn |> open_page(talk) |> render_click("delete", %{"id" => poll.id})

      other_view = build_conn() |> sign_in_user(other_user) |> open_page(other_talk)
      assert listed_titles(other_view) == ["Not yours"]
    end
  end

  describe "editing a Poll" do
    test "starts from the Poll as it is", %{conn: conn, talk: talk} do
      poll = answers_fixture(talk, ["Yes", "No", "Maybe"])
      view = open_edit_form(conn, talk, poll)

      assert has_element?(view, "#poll-form input[value='Ready?']")
      assert has_element?(view, "#option-count", "3")
      assert has_element?(view, "#poll-form input[type=checkbox][checked]")
      assert answers(view) == ["Yes", "No", "Maybe"]
      refute has_element?(view, "#add-poll")
    end

    test "changes the title and the number of options, and keeps its place", ctx do
      poll = poll_fixture(ctx.talk, %{title: "First"})
      poll_fixture(ctx.talk, %{title: "Second"})

      view = open_edit_form(ctx.conn, ctx.talk, poll)
      refute has_element?(view, "#poll-form input[type=checkbox][checked]")
      view |> element("#more-options") |> render_click()
      view |> form("#poll-form", poll: %{title: "Renamed"}) |> render_submit()

      refute has_element?(view, "#poll-form")
      assert listed_titles(view) == ["Renamed", "Second"]
      assert has_element?(view, "#polls-#{poll.id}", "Letters A to E")
      assert ctx.conn |> open_page(ctx.talk) |> listed_titles() == ["Renamed", "Second"]
    end

    test "keeps the identity of answers that are moved or reworded", ctx do
      poll = answers_fixture(ctx.talk, ["Yes", "No", "Maybe"])
      [yes, _no, maybe] = option_ids(ctx)

      view = open_edit_form(ctx.conn, ctx.talk, poll)
      view |> element("#move-answer-up-2") |> render_click()
      view |> element("#remove-answer-1") |> render_click()
      view |> element("#more-options") |> render_click()
      type(view, %{answers: %{2 => "Perhaps", 3 => "Never"}})
      save(view)

      assert listed_answers(view) == [{"A", "Yes"}, {"B", "Perhaps"}, {"C", "Never"}]
      assert [^yes, ^maybe, new] = option_ids(ctx)
      assert new not in Enum.map(poll.options, & &1.id)
    end

    test "keeps the identity of options when answers are added or cleared", ctx do
      poll = poll_fixture(ctx.talk, %{title: "Ready?", options: [%{text: nil}, %{text: nil}]})
      ids = option_ids(ctx)

      view = open_edit_form(ctx.conn, ctx.talk, poll)
      type(view, %{provide_answers: "true"})
      type(view, %{answers: answer_params(["Yes", "No"])})
      save(view)
      assert listed_answers(view) == [{"A", "Yes"}, {"B", "No"}]
      assert option_ids(ctx) == ids

      view |> element("#edit-poll-#{poll.id}") |> render_click()
      type(view, %{provide_answers: "false"})
      save(view)
      assert has_element?(view, "#polls", "Letters A to B")
      assert option_ids(ctx) == ids
    end

    test "brings back the same options when − is undone with +", ctx do
      poll = answers_fixture(ctx.talk, ["Yes", "No", "Maybe", "Later"])
      ids = option_ids(ctx)

      view = open_edit_form(ctx.conn, ctx.talk, poll)
      for _ <- 1..2, do: view |> element("#fewer-options") |> render_click()
      for _ <- 1..3, do: view |> element("#more-options") |> render_click()
      assert answers(view) == ["Yes", "No", "Maybe", "Later", ""]

      view |> element("#fewer-options") |> render_click()
      save(view)
      assert option_ids(ctx) == ids
    end

    test "ignores what was typed for another Poll just before its form opened", ctx do
      first = poll_fixture(ctx.talk, %{title: "First"})
      second = poll_fixture(ctx.talk, %{title: "Second"})
      view = open_edit_form(ctx.conn, ctx.talk, second)
      sent_too_late = %{"poll" => %{"id" => to_string(first.id), "title" => "First!"}}

      render_change(view, "change", sent_too_late)
      render_submit(view, "save", sent_too_late)
      assert has_element?(view, "#poll-form input[value='Second']")

      save(view)
      assert listed_titles(view) == ["First", "Second"]
    end

    test "has the same checks as creating one", %{conn: conn, talk: talk} do
      poll_fixture(talk, %{title: "Taken"})
      poll = answers_fixture(talk, ["Yes", "No"])
      view = open_edit_form(conn, talk, poll)

      for {title, error} <- [
            {"", "can't be blank"},
            {"?!", "needs more than punctuation"},
            {String.duplicate("a", 201), "should be at most 200 character(s)"},
            {"taken!", "Another poll in this talk has the same title."}
          ] do
        view |> form("#poll-form", poll: %{title: title}) |> render_submit()
        assert has_element?(view, "#poll-form", error)
      end

      type(view, %{title: "Ready?", answers: answer_params(["Yes", ""])})
      save(view)
      assert has_element?(view, "#poll-options-error", "1 of 2 answers are blank.")

      type(view, %{answers: answer_params(["Yes", String.duplicate("a", 101)])})
      save(view)
      assert has_element?(view, "#poll-answers", "should be at most 100 character(s)")

      assert listed_answers(open_page(conn, talk)) == [{"A", "Yes"}, {"B", "No"}]
    end

    test "allows a title that only differs in capitals from the old one", ctx do
      poll = poll_fixture(ctx.talk, %{title: "ready"})
      view = open_edit_form(ctx.conn, ctx.talk, poll)
      view |> form("#poll-form", poll: %{title: "Ready?"}) |> render_submit()
      assert listed_titles(view) == ["Ready?"]
    end

    test "can be cancelled", %{conn: conn, talk: talk} do
      poll = poll_fixture(talk, %{title: "Ready?"})
      view = open_edit_form(conn, talk, poll)
      type(view, %{title: "Changed"})
      view |> element("#cancel-poll") |> render_click()

      refute has_element?(view, "#poll-form")
      assert listed_titles(view) == ["Ready?"]
    end

    test "saves over an edit made on another page", ctx do
      poll = answers_fixture(ctx.talk, ["Yes", "No", "Maybe"])
      view = open_edit_form(ctx.conn, ctx.talk, poll)

      other_tab = open_edit_form(ctx.conn, ctx.talk, poll)
      other_tab |> element("#remove-answer-2") |> render_click()
      type(other_tab, %{title: "Changed", answers: %{0 => "Yep"}})
      save(other_tab)

      save(view)
      assert listed_titles(view) == ["Ready?"]
      assert listed_answers(view) == [{"A", "Yes"}, {"B", "No"}, {"C", "Maybe"}]
    end

    test "says so if the Poll has been deleted", %{conn: conn, talk: talk} do
      poll = poll_fixture(talk)
      editing = open_edit_form(conn, talk, poll)
      listing = open_page(conn, talk)
      deleting = open_edit_form(conn, talk, poll)

      # Deleting a Poll also closes the form it is being edited in.
      deleting |> element("#delete-poll-#{poll.id}") |> render_click()
      refute has_element?(deleting, "#poll-form")

      save(editing)
      listing |> element("#edit-poll-#{poll.id}") |> render_click()

      for view <- [editing, listing] do
        assert has_element?(view, "#flash-error", "deleted")
        refute has_element?(view, "#poll-form")
        assert listed_titles(view) == []
      end
    end

    test "isn't possible for someone else's Poll", %{conn: conn, talk: talk} do
      poll = poll_fixture(talk_fixture(user_fixture()), %{title: "Not yours"})
      view = open_page(conn, talk)
      render_click(view, "edit", %{"id" => to_string(poll.id)})
      refute has_element?(view, "#poll-form")
    end

    test "works at and over the Poll limit", ctx do
      [poll | _] = fill_past_limit(ctx, 6)
      view = open_edit_form(ctx.conn, ctx.talk, poll)
      view |> form("#poll-form", poll: %{title: "Renamed"}) |> render_submit()

      assert hd(listed_titles(view)) == "Renamed"
      assert has_element?(view, "#poll-limit-message")
    end
  end

  describe "the Poll limit" do
    test "is counted in the heading on the Free plan", %{conn: conn, talk: talk} do
      poll_fixture(talk)
      poll = poll_fixture(talk)
      view = open_page(conn, talk)
      assert has_element?(view, "h1", "2 of 5 Polls")

      add_poll(view, "Third")
      assert has_element?(view, "h1", "3 of 5 Polls")

      view |> element("#delete-poll-#{poll.id}") |> render_click()
      assert has_element?(view, "h1", "2 of 5 Polls")
    end

    test "counts only this Talk's Polls", %{conn: conn, user: user, talk: talk} do
      fill(talk_fixture(user), 5)
      assert conn |> open_page(talk) |> has_element?("h1", "0 of 5 Polls")
    end

    test "replaces the new Poll form with a message, until one is deleted", ctx do
      [poll | _] = fill(ctx.talk, 4)
      view = open_page(ctx.conn, ctx.talk)
      refute has_element?(view, "#poll-limit-message")

      add_poll(view, "Fifth")

      assert has_element?(
               view,
               "#poll-limit-message",
               "This talk has 5 Polls, the most the Free plan allows. Delete one to add another."
             )

      refute has_element?(view, "#add-poll")
      refute has_element?(view, "#poll-form")

      view |> element("#delete-poll-#{poll.id}") |> render_click()
      refute has_element?(view, "#poll-limit-message")
      assert has_element?(view, "#add-poll")
    end

    test "can't be passed with two open pages", %{conn: conn, talk: talk} do
      [poll | _] = fill(talk, 4)
      view = open_form(conn, talk)
      other_tab = open_page(conn, talk)
      add_poll(other_tab, "From the other tab")

      view |> form("#poll-form", poll: %{title: "One too many"}) |> render_submit()

      assert has_element?(view, "#poll-limit-message")
      refute has_element?(view, "#poll-form")
      assert List.last(listed_titles(view)) == "From the other tab"
      assert conn |> open_page(talk) |> listed_titles() |> length() == 5

      # What was typed is still there once there is room for it.
      view |> element("#delete-poll-#{poll.id}") |> render_click()
      assert has_element?(view, "#poll-form input[value='One too many']")
      save(view)
      assert List.last(listed_titles(view)) == "One too many"
    end

    test "doesn't exist on Paid plans", %{conn: conn, user: user, talk: talk} do
      {:ok, _} = Accounts.set_user_plan(user, :pro)
      view = open_page(conn, talk)
      assert heading(view) == "0 Polls"

      add_poll(view, "First")
      assert heading(view) == "1 Poll"

      fill(talk, 5)
      view = open_page(conn, talk)
      assert heading(view) == "6 Polls"
      add_poll(view, "Seventh")
      assert heading(view) == "7 Polls"
    end

    test "leaves a Talk over the limit with all its Polls, which can be deleted", ctx do
      [first, second, third | _] = fill_past_limit(ctx, 7)
      view = open_page(ctx.conn, ctx.talk)

      assert heading(view) == "7 Polls"
      assert length(listed_titles(view)) == 7

      assert has_element?(
               view,
               "#poll-limit-message",
               "This talk has 7 Polls, more than the 5 the Free plan allows. Delete 3 to add another."
             )

      for poll <- [first, second] do
        view |> element("#delete-poll-#{poll.id}") |> render_click()
        refute has_element?(view, "#add-poll")
      end

      view |> element("#delete-poll-#{third.id}") |> render_click()
      assert heading(view) == "4 of 5 Polls"
      assert has_element?(view, "#add-poll")
    end
  end

  defp answers_fixture(talk, answers),
    do: poll_fixture(talk, %{title: "Ready?", options: Enum.map(answers, &%{text: &1})})

  defp open_edit_form(conn, talk, poll) do
    view = open_page(conn, talk)
    view |> element("#edit-poll-#{poll.id}") |> render_click()
    view
  end

  defp poll_id(%{user: user, talk: talk}, title) do
    Enum.find(Polls.list_polls(Scope.for_user(user), talk.id), &(&1.title == title)).id
  end

  # For a Talk with one Poll.
  defp option_ids(%{user: user, talk: talk}) do
    [poll] = Polls.list_polls(Scope.for_user(user), talk.id)
    Enum.map(poll.options, & &1.id)
  end

  defp fill(talk, count), do: for(_ <- 1..count, do: poll_fixture(talk))

  # A Talk keeps its Polls when its Speaker moves to a lower Plan.
  defp fill_past_limit(%{user: user, talk: talk}, count) do
    {:ok, user} = Accounts.set_user_plan(user, :pro)
    polls = fill(talk, count)
    {:ok, _} = Accounts.set_user_plan(user, :free)
    polls
  end

  defp add_poll(view, title) do
    view |> element("#add-poll") |> render_click()
    view |> form("#poll-form", poll: %{title: title}) |> render_submit()
  end

  defp heading(view), do: view |> texts("h1") |> hd()

  defp open_form_with_answers(conn, talk, answers) do
    view = open_form(conn, talk)
    type(view, %{title: "Ready?", provide_answers: "true"})
    type(view, %{answers: answer_params(answers)})
    view
  end

  defp answer_params(answers) do
    for {text, i} <- Enum.with_index(answers), into: %{}, do: {i, text}
  end

  defp type(view, attrs), do: view |> form("#poll-form", poll: attrs) |> render_change()
  defp save(view), do: view |> form("#poll-form") |> render_submit()

  defp answers(view) do
    view |> find("#poll-answers input[type=text]") |> LazyHTML.attribute("value")
  end

  defp preview_texts(view, poll) do
    ["data:image/svg+xml;base64," <> svg] =
      view |> find("#poll-preview-#{poll.id} img") |> LazyHTML.attribute("src")

    for node <- svg |> Base.decode64!() |> LazyHTML.from_fragment() |> LazyHTML.query("text"),
        do: LazyHTML.text(node)
  end

  defp listed_titles(view), do: texts(view, "#polls h2")

  defp listed_answers(view),
    do: Enum.zip(texts(view, "#polls li b"), texts(view, "#polls li span"))

  defp texts(view, selector) do
    for node <- find(view, selector) do
      node |> LazyHTML.text() |> String.replace(~r/\s+/, " ") |> String.trim()
    end
  end

  defp find(view, selector),
    do: view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query(selector)
end
