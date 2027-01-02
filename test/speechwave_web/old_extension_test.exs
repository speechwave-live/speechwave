defmodule SpeechwaveWeb.OldExtensionTest do
  @moduledoc """
  The warning a Speaker gets while the Chrome extension connected to a Talk is
  too old for Polls. Extensions connect on the real reaction channel.
  """
  use SpeechwaveWeb.PollCase

  alias SpeechwaveWeb.ExtensionConnections

  @warning "#old-extension-warning"
  @text "Your Chrome extension is too old for Polls. Update it to use them."

  # What extensions without Poll support say when they join.
  @old_extensions [
    {"no API version", %{}},
    {"API version 1", %{"api_version" => 1}},
    {"API version 2", %{"api_version" => 2}},
    {"support for something else", %{"api_version" => 2, "supports" => ["other"]}},
    {"a malformed list", %{"api_version" => 2, "supports" => "polls"}}
  ]

  setup %{conn: conn, user: user}, do: {:ok, conn: sign_in_user(conn, user)}

  defp open_polls_page(conn, talk) do
    {:ok, view, _html} = live(conn, "/talks/#{talk.id}/polls")
    view
  end

  defp open_dashboard(conn) do
    {:ok, view, _html} = live(conn, "/dashboard")
    view
  end

  defp select_talk(view, talk),
    do:
      view
      |> element("#talk-list button[phx-value-id='#{talk.id}']", talk.title)
      |> render_click()

  # Connecting and disconnecting return once the open pages have been told about
  # the change. Messages go out in the order of subscribing, so a page opened
  # before the call has its message by the time the test's own arrives.
  defp connect_old(talk, user, params \\ %{"api_version" => 2}), do: join_as(talk, user, params)

  defp connect_new(talk, user),
    do: join_as(talk, user, %{"api_version" => 2, "supports" => ["polls"]})

  defp join_as(talk, user, params) do
    :ok = ExtensionConnections.subscribe(user)
    channel = connect_extension(talk, user, params)
    await_change(:joins, channel)
    channel
  end

  defp disconnect(channel, user) do
    :ok = ExtensionConnections.subscribe(user)
    Process.unlink(channel.channel_pid)
    ChannelTest.close(channel)
    await_change(:leaves, channel)
  end

  # Names the connection, because the one from `setup` may still be announced.
  defp await_change(kind, channel) do
    key = "conn:#{inspect(channel.channel_pid)}"

    assert_receive %Phoenix.Socket.Broadcast{
                     event: "presence_diff",
                     payload: %{^kind => %{^key => _}}
                   },
                   1_000
  end

  describe "on the Polls page" do
    for {label, params} <- @old_extensions do
      test "comes and goes with an extension that declares #{label}", ctx do
        view = open_polls_page(ctx.conn, ctx.talk)
        refute has_element?(view, @warning)

        old = connect_old(ctx.talk, ctx.user, unquote(Macro.escape(params)))
        assert has_element?(view, @warning, @text)

        disconnect(old, ctx.user)
        refute has_element?(view, @warning)
      end
    end

    test "doesn't come with an extension that supports Polls", ctx do
      view = open_polls_page(ctx.conn, ctx.talk)
      connect_new(ctx.talk, ctx.user)
      refute has_element?(view, @warning)
    end

    test "is there when the page opens after the extension connected", ctx do
      connect_old(ctx.talk, ctx.user)
      assert has_element?(open_polls_page(ctx.conn, ctx.talk), @warning, @text)
    end

    test "stays until the last old extension has disconnected", ctx do
      view = open_polls_page(ctx.conn, ctx.talk)
      first = connect_old(ctx.talk, ctx.user)
      second = connect_old(ctx.talk, ctx.user)

      disconnect(first, ctx.user)
      assert has_element?(view, @warning)

      disconnect(second, ctx.user)
      refute has_element?(view, @warning)
    end

    test "is only for the Talk the extension is connected to", ctx do
      other_talk = talk_fixture(ctx.user)
      view = open_polls_page(ctx.conn, other_talk)

      connect_old(ctx.talk, ctx.user)
      refute has_element?(view, @warning)
    end
  end

  describe "in the Talk's panel on the Dashboard" do
    test "comes and goes with an old extension", ctx do
      view = open_dashboard(ctx.conn)
      select_talk(view, ctx.talk)
      refute has_element?(view, @warning)

      old = connect_old(ctx.talk, ctx.user)
      assert has_element?(view, "#selected-talk-qr #{@warning}", @text)

      disconnect(old, ctx.user)
      refute has_element?(view, @warning)
    end

    test "doesn't come with an extension that supports Polls", ctx do
      view = open_dashboard(ctx.conn)
      select_talk(view, ctx.talk)
      connect_new(ctx.talk, ctx.user)
      refute has_element?(view, @warning)
    end

    test "is only for a Talk that has Polls", ctx do
      no_polls = talk_fixture(ctx.user)
      view = open_dashboard(ctx.conn)
      select_talk(view, no_polls)

      connect_old(no_polls, ctx.user)
      refute has_element?(view, @warning)
    end

    test "follows the selected Talk", ctx do
      other_talk = talk_fixture(ctx.user)
      poll_fixture(other_talk)
      view = open_dashboard(ctx.conn)
      connect_old(ctx.talk, ctx.user)
      refute has_element?(view, @warning)

      select_talk(view, ctx.talk)
      assert has_element?(view, @warning)

      select_talk(view, other_talk)
      refute has_element?(view, @warning)

      # Creating a Talk selects it, and it has no Polls yet.
      select_talk(view, ctx.talk)
      view |> form("#talk-form", talk: %{title: "New", slug: "new-talk"}) |> render_submit()
      assert has_element?(view, "#selected-talk-qr h2", "New")
      refute has_element?(view, @warning)
    end
  end
end
