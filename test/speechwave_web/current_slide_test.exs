defmodule SpeechwaveWeb.CurrentSlideTest do
  @moduledoc """
  Follows a slide number the whole way through the server: the Chrome extension
  reports it on the reaction channel, a Participant opens the Participant page,
  and their Reaction is stored with it.
  """
  use SpeechwaveWeb.ConnCase

  import Ecto.Query
  import Phoenix.LiveViewTest
  import Speechwave.AccountsFixtures
  import Speechwave.TalksFixtures

  # Not imported: several of its names clash with Plug.Conn and LiveViewTest.
  alias Phoenix.ChannelTest
  require ChannelTest

  # SQLite hands out the same talk ids again after each test's rollback, so a
  # slide or Place left by the previous test could be taken for this one's.
  setup do
    for server <- [Speechwave.CurrentSlides, Speechwave.ParticipantPlaces] do
      :ok = Supervisor.terminate_child(Speechwave.Supervisor, server)
      {:ok, _pid} = Supervisor.restart_child(Speechwave.Supervisor, server)
    end

    user = user_fixture()
    talk = talk_fixture(user, %{slug: "slides-#{System.unique_integer([:positive])}"})
    {:ok, session} = Speechwave.Talks.start_session(talk)
    {:ok, user: user, talk: talk, session: session}
  end

  defp connect_extension(talk, user) do
    {:ok, _, channel} =
      SpeechwaveWeb.UserSocket
      |> ChannelTest.socket(nil, %{})
      |> ChannelTest.subscribe_and_join("reactions:#{talk.slug}", %{"api_key" => user.api_key})

    channel
  end

  defp report_slide(channel, slide) do
    ref = ChannelTest.push(channel, "slide_changed", %{"slide" => slide})
    ChannelTest.assert_reply(ref, :ok)
  end

  # Closes the extension's connection and waits until the server has dealt with
  # it: the :DOWN proves the channel is gone, and :sys.get_state/1 is answered
  # only after CurrentSlides has handled its own :DOWN for the same process.
  defp disconnect_extension(channel) do
    Process.unlink(channel.channel_pid)
    ref = Process.monitor(channel.channel_pid)
    ChannelTest.close(channel)
    assert_receive {:DOWN, ^ref, :process, _, _}
    :sys.get_state(Speechwave.CurrentSlides)
  end

  # Opens the Participant page and claims a Place, as a real browser does.
  defp join_talk(conn, talk) do
    {:ok, view, _html} = live(conn, "/t/#{talk.slug}")
    render_hook(view, "participant_key", %{"id" => Ecto.UUID.generate()})
    view
  end

  # Sends one Reaction and returns the slide number it was stored with.
  defp react(view, session) do
    render_click(view, "react", %{"emoji" => "❤️"})

    Speechwave.Repo.one!(
      from r in Speechwave.Reactions.Reaction,
        where: r.talk_session_id == ^session.id,
        order_by: [desc: r.id],
        limit: 1,
        select: r.slide_number
    )
  end

  test "a Participant who joins mid-slide reacts to the slide being shown", ctx do
    ctx.talk |> connect_extension(ctx.user) |> report_slide(3)

    assert ctx.conn |> join_talk(ctx.talk) |> react(ctx.session) == 3
  end

  test "a slide from a closed extension connection isn't given to new Participants", ctx do
    channel = connect_extension(ctx.talk, ctx.user)
    report_slide(channel, 3)
    disconnect_extension(channel)

    assert ctx.conn |> join_talk(ctx.talk) |> react(ctx.session) == 0
  end

  # The extension can stay connected without ever reporting that it left its
  # last slide, for example when the Speaker closes the Google Slides tab.
  test "a slide from a stopped Session isn't given to the next Session's Participants", ctx do
    channel = connect_extension(ctx.talk, ctx.user)
    report_slide(channel, 3)

    ref = ChannelTest.push(channel, "stop_session", %{"session_id" => ctx.session.id})
    ChannelTest.assert_reply(ref, :ok)
    {:ok, next_session} = Speechwave.Talks.start_session(ctx.talk)

    assert ctx.conn |> join_talk(ctx.talk) |> react(next_session) == 0
  end

  test "stopping a Session that already expired also forgets its slide", ctx do
    channel = connect_extension(ctx.talk, ctx.user)
    report_slide(channel, 3)
    {:ok, _} = Speechwave.Talks.stop_session(ctx.session)

    ref = ChannelTest.push(channel, "stop_session", %{"session_id" => ctx.session.id})
    ChannelTest.assert_reply(ref, :ok)
    {:ok, next_session} = Speechwave.Talks.start_session(ctx.talk)

    assert ctx.conn |> join_talk(ctx.talk) |> react(next_session) == 0
  end

  test "stopping an old Session keeps the slide of the one now running", ctx do
    channel = connect_extension(ctx.talk, ctx.user)
    {:ok, running} = Speechwave.Talks.start_session(ctx.talk)
    report_slide(channel, 3)

    ref = ChannelTest.push(channel, "stop_session", %{"session_id" => ctx.session.id})
    ChannelTest.assert_reply(ref, :ok)

    assert ctx.conn |> join_talk(ctx.talk) |> react(running) == 3
  end

  # The Pro plan has no Participant limit, so its Participants skip the Place
  # claim and are connected as soon as the page mounts.
  test "a Participant on an unlimited Plan also joins on the slide being shown", ctx do
    ctx.user |> Ecto.Changeset.change(plan: :pro) |> Speechwave.Repo.update!()
    ctx.talk |> connect_extension(ctx.user) |> report_slide(3)

    assert ctx.conn |> join_talk(ctx.talk) |> react(ctx.session) == 3
  end

  test "a Participant who joined mid-slide follows later slide changes", ctx do
    channel = connect_extension(ctx.talk, ctx.user)
    report_slide(channel, 3)
    view = join_talk(ctx.conn, ctx.talk)
    report_slide(channel, 4)

    assert react(view, ctx.session) == 4
  end

  test "joining after the Speaker leaves the slideshow gives a General reaction", ctx do
    channel = connect_extension(ctx.talk, ctx.user)
    report_slide(channel, 3)
    report_slide(channel, 0)

    assert ctx.conn |> join_talk(ctx.talk) |> react(ctx.session) == 0
  end

  test "a slide shown in one Talk isn't given to another Talk's Participants", ctx do
    other = talk_fixture(ctx.user, %{slug: "other-#{System.unique_integer([:positive])}"})
    other |> connect_extension(ctx.user) |> report_slide(3)

    assert ctx.conn |> join_talk(ctx.talk) |> react(ctx.session) == 0
  end
end
