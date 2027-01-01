defmodule SpeechwaveWeb.PollsLiveTest do
  use SpeechwaveWeb.ConnCase

  import Phoenix.LiveViewTest
  import Speechwave.AccountsFixtures
  import Speechwave.TalksFixtures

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

  describe "the list" do
    test "says so when there are no Polls", %{conn: conn, talk: talk} do
      assert conn |> open_page(talk) |> has_element?("#no-polls")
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
