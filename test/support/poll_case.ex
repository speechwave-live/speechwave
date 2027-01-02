defmodule SpeechwaveWeb.PollCase do
  @moduledoc """
  For tests that follow a Poll through the server: the Chrome extension reports
  slides on the real channel, and Participants use the real page.

  Gives each test a Talk with one Poll ("Which one?", with the answers Postgres
  and SQLite) and a connected extension.
  """
  use ExUnit.CaseTemplate

  import Phoenix.ConnTest, only: [get: 2]
  import Phoenix.LiveViewTest
  import Speechwave.AccountsFixtures
  import Speechwave.TalksFixtures

  # Not imported: several of its names clash with Plug.Conn and LiveViewTest.
  alias Phoenix.ChannelTest
  alias Speechwave.Talks
  require ChannelTest

  @endpoint SpeechwaveWeb.Endpoint

  # The default of 100 ms is too short when test partitions share the computer.
  @reply_timeout 1_000

  using do
    quote do
      use SpeechwaveWeb.ConnCase

      import Phoenix.LiveViewTest
      import Speechwave.DataCase, only: [hold_connection: 0]
      import Speechwave.TalksFixtures
      import SpeechwaveWeb.PollCase

      alias Phoenix.ChannelTest
      require ChannelTest

      setup :set_up_poll
    end
  end

  # SQLite hands out the same talk ids again after each test's rollback, so a
  # slide, Place or connected extension left by the previous test could be taken
  # for this one's.
  def set_up_poll(_context) do
    for server <- [
          Speechwave.CurrentSlides,
          Speechwave.ParticipantPlaces,
          SpeechwaveWeb.Presence
        ] do
      :ok = Supervisor.terminate_child(Speechwave.Supervisor, server)
      {:ok, _pid} = Supervisor.restart_child(Speechwave.Supervisor, server)
    end

    user = user_fixture()
    slug = "polls-#{System.unique_integer([:positive])}"
    talk = talk_fixture(user, %{title: "Databases", slug: slug})

    poll =
      poll_fixture(talk, %{title: "Which one?", options: [%{text: "Postgres"}, %{text: "SQLite"}]})

    {:ok, user: user, talk: talk, poll: poll, extension: connect_extension(talk, user)}
  end

  # `params` are what the extension says about itself when it joins.
  def connect_extension(
        talk,
        user,
        params \\ %{"api_version" => 2, "supports" => ["polls"]}
      ) do
    {:ok, _, channel} =
      SpeechwaveWeb.UserSocket
      |> ChannelTest.socket(nil, %{})
      |> ChannelTest.subscribe_and_join(
        "reactions:#{talk.slug}",
        Map.put(params, "api_key", user.api_key)
      )

    channel
  end

  def report(channel, slide, poll_id \\ nil, aspect \\ 1.78) do
    payload = %{"slide" => slide, "poll_id" => poll_id, "slide_aspect" => aspect}
    ref = ChannelTest.push(channel, "slide_changed", payload)
    ChannelTest.assert_reply(ref, :ok, _, @reply_timeout)
  end

  def start_session(channel) do
    ref = ChannelTest.push(channel, "start_session", %{})
    ChannelTest.assert_reply(ref, :ok, %{session_id: id}, @reply_timeout)
    Talks.get_session!(id)
  end

  def stop_session(channel, session) do
    ref = ChannelTest.push(channel, "stop_session", %{"session_id" => session.id})
    ChannelTest.assert_reply(ref, :ok, _, @reply_timeout)
  end

  # Closes the extension's connection and waits until the server has dealt with
  # it. Nothing is forgotten yet: see `end_grace_period/1`.
  def disconnect_extension(channel) do
    Process.unlink(channel.channel_pid)
    ref = Process.monitor(channel.channel_pid)
    ChannelTest.close(channel)
    assert_receive {:DOWN, ^ref, :process, _, _}, @reply_timeout
    :sys.get_state(Speechwave.CurrentSlides)
  end

  # What the server's own timer does 30 seconds after an extension disconnects.
  def end_grace_period(channel) do
    send(Speechwave.CurrentSlides, {:forget_report, channel.channel_pid})
    :sys.get_state(Speechwave.CurrentSlides)
  end

  # Opens the Participant page and claims a Place, as a real browser does.
  # The same `id` is the same browser coming back.
  def join_talk(conn, talk, id \\ Ecto.UUID.generate()) do
    {:ok, view, _html} = live(conn, "/t/#{talk.slug}")
    render_hook(view, "participant_key", %{"id" => id})
    view
  end

  def vote(view, letter),
    do: view |> element("#poll-options button", letter) |> render_click()

  def assert_poll_open(view, title \\ "Which one?") do
    assert has_element?(view, "h1#poll-title", title)
    refute has_element?(view, "#emoji-buttons")
  end

  def assert_emoji(view) do
    assert has_element?(view, "#emoji-buttons")
    refute has_element?(view, "#poll-options")
  end
end
