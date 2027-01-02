defmodule SpeechwaveWeb.ReactionChannelTest do
  use SpeechwaveWeb.ChannelCase

  @moduletag :capture_log

  import Speechwave.AccountsFixtures
  import Speechwave.TalksFixtures

  alias Speechwave.Accounts.Scope
  alias Speechwave.Plans

  setup do
    user = user_fixture()
    talk = talk_fixture(user, %{title: "Test Talk", slug: "test-talk"})
    {:ok, socket} = connect(SpeechwaveWeb.UserSocket, %{})
    {:ok, socket: socket, talk: talk, user: user}
  end

  defp channel_join(socket, slug, api_key) do
    subscribe_and_join(socket, "reactions:#{slug}", %{"api_key" => api_key})
  end

  test "joins when api_key is valid and user owns the talk", %{
    socket: socket,
    talk: talk,
    user: user
  } do
    assert {:ok, _, _} = channel_join(socket, talk.slug, user.api_key)
  end

  # Phoenix logs every channel join with its params at :info. The API key is a
  # credential, so it must be filtered out of that line, as passwords are.
  test "the join log does not contain the API key", %{socket: socket, talk: talk, user: user} do
    previous_level = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: previous_level) end)

    log =
      ExUnit.CaptureLog.capture_log([level: :info], fn ->
        assert {:ok, _, _} = channel_join(socket, talk.slug, user.api_key)
      end)

    assert log =~ "JOINED reactions:#{talk.slug}"
    assert log =~ ~s("api_key" => "[FILTERED]")
    refute log =~ user.api_key
  end

  describe "join reply keys" do
    # The wire contract for each API version, written out literally so a test
    # can't pass by repeating the code's own renames.
    @v1_tuning_keys ~w(
      default_overlay_size_percent min_overlay_size_percent overlay_margin_px
      emoji_font_size_ratio emoji_rise_ratio
      firework_font_size_ratio firework_center_x_ratio firework_center_y_ratio
      firework_spread_min_ratio firework_spread_range_ratio
    )a

    @v2_tuning_keys ~w(
      default_reaction_overlay_size_percent min_reaction_overlay_size_percent
      reaction_overlay_margin_px
      emoji_font_size_ratio emoji_rise_ratio
      fireworks_font_size_ratio fireworks_center_x_ratio fireworks_center_y_ratio
      fireworks_spread_min_ratio fireworks_spread_range_ratio
    )a

    for {label, params} <- [{"v1 (no version)", %{}}, {"v1", %{"api_version" => 1}}] do
      test "#{label} gets the original key names", %{socket: socket, talk: talk, user: user} do
        {:ok, payload, _} =
          join_with_params(socket, talk, user, unquote(Macro.escape(params)))

        tuning = Speechwave.ExtensionTuning.current()

        assert payload.settings == %{
                 overlay_size_percent: tuning.default_reaction_overlay_size_percent,
                 fireworks_enabled: true
               }

        # Exactly today's v1 tuning keys, each carrying the value of the
        # canonical key it was renamed from.
        assert Enum.sort(Map.keys(payload.tuning)) == Enum.sort(@v1_tuning_keys)

        for {v1_key, canonical_key} <- [
              default_overlay_size_percent: :default_reaction_overlay_size_percent,
              min_overlay_size_percent: :min_reaction_overlay_size_percent,
              overlay_margin_px: :reaction_overlay_margin_px,
              emoji_font_size_ratio: :emoji_font_size_ratio,
              emoji_rise_ratio: :emoji_rise_ratio,
              firework_font_size_ratio: :fireworks_font_size_ratio,
              firework_center_x_ratio: :fireworks_center_x_ratio,
              firework_center_y_ratio: :fireworks_center_y_ratio,
              firework_spread_min_ratio: :fireworks_spread_min_ratio,
              firework_spread_range_ratio: :fireworks_spread_range_ratio
            ] do
          assert payload.tuning[v1_key] == Map.fetch!(tuning, canonical_key)
        end
      end
    end

    test "v2 gets the new key names and none of the old ones", %{
      socket: socket,
      talk: talk,
      user: user
    } do
      {:ok, payload, _} = join_with_params(socket, talk, user, %{"api_version" => 2})
      tuning = Speechwave.ExtensionTuning.current()

      assert payload.settings == %{
               reaction_overlay_size_percent: tuning.default_reaction_overlay_size_percent,
               fireworks_enabled: true
             }

      assert payload.tuning == tuning
      assert Enum.sort(Map.keys(payload.tuning)) == Enum.sort(@v2_tuning_keys)
    end

    for {label, params, key} <- [
          {"v1", %{}, :overlay_size_percent},
          {"v2", %{"api_version" => 2}, :reaction_overlay_size_percent}
        ] do
      test "#{label} uses the user's explicit size when set", %{
        socket: socket,
        talk: talk,
        user: user
      } do
        {:ok, user} =
          Speechwave.Accounts.update_extension_settings(user, %{
            "reaction_overlay_size_percent" => 55
          })

        {:ok, payload, _} = join_with_params(socket, talk, user, unquote(Macro.escape(params)))
        assert payload.settings[unquote(key)] == 55
      end
    end
  end

  test "rejects join for unknown slug", %{socket: socket, user: user} do
    assert {:error, %{reason: "not_found"}} = channel_join(socket, "nonexistent", user.api_key)
  end

  test "rejects join for invalid api_key", %{socket: socket, talk: talk} do
    assert {:error, %{reason: "unauthorized"}} = channel_join(socket, talk.slug, "badkey")
  end

  test "rejects join when api_key belongs to a user who does not own the talk", %{
    socket: socket,
    talk: talk
  } do
    other_user = user_fixture()

    assert {:error, %{reason: "unauthorized"}} =
             channel_join(socket, talk.slug, other_user.api_key)
  end

  describe "API version" do
    @describetag :capture_log

    defp join_with_params(socket, talk, user, extra) do
      subscribe_and_join(
        socket,
        "reactions:#{talk.slug}",
        Map.merge(%{"api_key" => user.api_key}, extra)
      )
    end

    test "declaring version 1 joins like a client that declares nothing", %{
      socket: socket,
      talk: talk,
      user: user
    } do
      assert {:ok, default_payload, _} = channel_join(socket, talk.slug, user.api_key)

      {:ok, socket2} = connect(SpeechwaveWeb.UserSocket, %{})

      assert {:ok, v1_payload, _} =
               join_with_params(socket2, talk, user, %{"api_version" => 1})

      assert v1_payload == default_payload
    end

    for {label, version} <- [
          {"3", 3},
          {"0", 0},
          {"a string", "1"},
          {"a float", 1.0},
          {"null", nil}
        ] do
      test "refuses unsupported version #{label}", %{socket: socket, talk: talk, user: user} do
        assert {:error, %{reason: "unsupported_api_version"}} =
                 join_with_params(socket, talk, user, %{"api_version" => unquote(version)})
      end
    end

    test "a successful join emits telemetry with the declared version", %{
      socket: socket,
      talk: talk,
      user: user
    } do
      ref =
        :telemetry_test.attach_event_handlers(self(), [[:speechwave, :api_version, :join]])

      assert {:ok, _, _} = join_with_params(socket, talk, user, %{"api_version" => 1})

      assert_receive {[:speechwave, :api_version, :join], ^ref, %{count: 1}, %{api_version: 1}}
    end

    test "an implicit version 1 join emits telemetry with version 1", %{
      socket: socket,
      talk: talk,
      user: user
    } do
      ref =
        :telemetry_test.attach_event_handlers(self(), [[:speechwave, :api_version, :join]])

      assert {:ok, _, _} = channel_join(socket, talk.slug, user.api_key)

      assert_receive {[:speechwave, :api_version, :join], ^ref, %{count: 1}, %{api_version: 1}}
    end

    test "the declared version is stored in the socket assigns", %{
      socket: socket,
      talk: talk,
      user: user
    } do
      assert {:ok, _, joined} = join_with_params(socket, talk, user, %{"api_version" => 1})
      assert joined.assigns.api_version == 1

      {:ok, socket2} = connect(SpeechwaveWeb.UserSocket, %{})
      assert {:ok, _, joined2} = channel_join(socket2, talk.slug, user.api_key)
      assert joined2.assigns.api_version == 1
    end

    test "a join rejected for another reason logs the declared version", %{
      socket: socket,
      user: user
    } do
      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert {:error, %{reason: "not_found"}} =
                   subscribe_and_join(socket, "reactions:nope", %{
                     "api_key" => user.api_key,
                     "api_version" => 1
                   })
        end)

      assert log =~ "not_found"
      assert log =~ "api_version 1"
    end

    test "a rejected join logs the declared version", %{socket: socket, talk: talk, user: user} do
      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert {:error, _} = join_with_params(socket, talk, user, %{"api_version" => 7})
        end)

      assert log =~ "unsupported_api_version"
      assert log =~ "api_version 7"
    end
  end

  describe "extension connection guardrail" do
    # Joins a channel on a fresh talk owned by `user`, then waits for the
    # channel's :after_join handler to finish. Presence.track runs inside that
    # handler, and :sys.get_state/1 is a call that is only answered after the
    # channel process has handled every message queued before it.
    defp join_new_talk(user) do
      talk = talk_fixture(user, %{slug: "guard-#{System.unique_integer([:positive])}"})
      {:ok, socket} = connect(SpeechwaveWeb.UserSocket, %{})
      result = channel_join(socket, talk.slug, user.api_key)

      with {:ok, _, joined} <- result do
        _ = :sys.get_state(joined.channel_pid)
      end

      result
    end

    test "many Presence entries on the talk topic no longer reject a join", %{
      socket: socket,
      talk: talk,
      user: user
    } do
      for i <- 1..20 do
        pid = start_supervised!({Agent, fn -> :ok end}, id: {:dummy, i})

        {:ok, _} =
          SpeechwaveWeb.Presence.track(pid, "reactions:#{talk.slug}", "dummy:#{i}", %{})
      end

      assert {:ok, _, _} = channel_join(socket, talk.slug, user.api_key)
    end

    test "a user can hold three connections, the fourth is rejected", %{user: user} do
      for _ <- 1..3, do: assert({:ok, _, _} = join_new_talk(user))
      assert {:error, %{reason: "capacity_reached"}} = join_new_talk(user)
    end

    test "over the Connection limit, v2 gets the canonical reason and v1 the old one", %{
      user: user
    } do
      for _ <- 1..3, do: assert({:ok, _, _} = join_new_talk(user))

      for {params, reason} <- [
            {%{}, "capacity_reached"},
            {%{"api_version" => 1}, "capacity_reached"},
            {%{"api_version" => 2}, "connection_limit_reached"}
          ] do
        talk = talk_fixture(user, %{slug: "v-#{System.unique_integer([:positive])}"})
        {:ok, socket} = connect(SpeechwaveWeb.UserSocket, %{})

        assert {:error, %{reason: ^reason}} =
                 subscribe_and_join(
                   socket,
                   "reactions:#{talk.slug}",
                   Map.put(params, "api_key", user.api_key)
                 )
      end
    end

    test "closing a connection frees a place", %{user: user} do
      [first | _] = for _ <- 1..3, do: elem(join_new_talk(user), 2)
      assert {:error, %{reason: "capacity_reached"}} = join_new_talk(user)

      # Presence removes a dead process's entry asynchronously and announces it
      # with a "presence_diff" broadcast on the topic. Waiting for that
      # broadcast (instead of sleeping) tells us exactly when the entry is gone.
      SpeechwaveWeb.ExtensionConnections.subscribe(user)

      Process.unlink(first.channel_pid)
      ref = Process.monitor(first.channel_pid)
      close(first)
      assert_receive {:DOWN, ^ref, :process, _, _}

      assert_receive %Phoenix.Socket.Broadcast{
                       event: "presence_diff",
                       payload: %{leaves: leaves}
                     }
                     when map_size(leaves) > 0

      assert {:ok, _, _} = join_new_talk(user)
    end

    test "another user is unaffected by the first user's connections", %{user: user} do
      for _ <- 1..3, do: assert({:ok, _, _} = join_new_talk(user))
      assert {:error, %{reason: "capacity_reached"}} = join_new_talk(user)

      assert {:ok, _, _} = join_new_talk(user_fixture())
    end

    test "not_found and unauthorized reasons are unchanged", %{
      socket: socket,
      talk: talk,
      user: user
    } do
      assert {:error, %{reason: "not_found"}} = channel_join(socket, "nope", user.api_key)
      assert {:error, %{reason: "unauthorized"}} = channel_join(socket, talk.slug, "badkey")
    end
  end

  test "pushes new_reaction to client when Endpoint broadcasts", %{
    socket: socket,
    talk: talk,
    user: user
  } do
    {:ok, _, _} = channel_join(socket, talk.slug, user.api_key)
    SpeechwaveWeb.Endpoint.broadcast!("reactions:#{talk.slug}", "new_reaction", %{emoji: "❤️"})
    assert_push "new_reaction", %{emoji: "❤️"}
  end

  for {label, params} <- [
        {"v1 (no version)", %{}},
        {"v1", %{"api_version" => 1}},
        {"v2", %{"api_version" => 2}}
      ] do
    describe "session management via channel, #{label}" do
      @api_params params
      @v2 params == %{"api_version" => 2}

      setup %{socket: socket, talk: talk, user: user} do
        {:ok, _, joined} =
          subscribe_and_join(
            socket,
            "reactions:#{talk.slug}",
            Map.put(@api_params, "api_key", user.api_key)
          )

        %{joined: joined, talk: talk, user: user}
      end

      test "start_session creates a session and replies with session_id and label", %{
        joined: joined
      } do
        ref = push(joined, "start_session", %{})
        assert_reply ref, :ok, %{session_id: session_id, label: "Session 1"}
        assert Speechwave.Talks.get_session(session_id) != nil
      end

      test "start_session always creates a fresh session, closing any prior active one", %{
        joined: joined
      } do
        ref1 = push(joined, "start_session", %{})
        assert_reply ref1, :ok, %{session_id: id1}
        ref2 = push(joined, "start_session", %{})
        assert_reply ref2, :ok, %{session_id: id2}
        refute id1 == id2
        assert Speechwave.Talks.get_session(id1).ended_at != nil
      end

      test "stop_session ends the active session", %{joined: joined} do
        ref = push(joined, "start_session", %{})
        assert_reply ref, :ok, %{session_id: session_id}
        ref2 = push(joined, "stop_session", %{"session_id" => session_id})
        assert_reply ref2, :ok
        assert Speechwave.Talks.get_session(session_id).ended_at != nil
      end

      test "stop_session returns error for unknown session_id", %{joined: joined} do
        ref = push(joined, "stop_session", %{"session_id" => 999_999})
        assert_reply ref, :error, %{reason: "not_found"}
      end

      test "stop_session returns error for a session belonging to a different talk",
           %{joined: joined, user: user} do
        other_talk = talk_fixture(user, %{slug: "other-#{System.unique_integer()}"})
        {:ok, other_session} = Speechwave.Talks.start_session(other_talk)
        ref = push(joined, "stop_session", %{"session_id" => other_session.id})
        assert_reply ref, :error, %{reason: "unauthorized"}
      end

      test "rejects start_session when monthly full-session limit is reached",
           %{joined: joined, talk: talk} do
        now = DateTime.utc_now() |> DateTime.truncate(:second)
        full_end = DateTime.add(now, 15 * 60, :second)

        limit = Plans.limit(:full_sessions_per_month, :free)

        for i <- 1..limit do
          Speechwave.Repo.insert!(%Speechwave.Talks.Session{
            talk_id: talk.id,
            label: "Seed #{i}",
            started_at: now,
            ended_at: full_end
          })
        end

        ref = push(joined, "start_session", %{})
        expected = if @v2, do: "monthly_session_limit_reached", else: "session_limit_reached"
        assert_reply ref, :error, %{reason: ^expected}
      end
    end
  end

  describe "slide_changed" do
    setup %{socket: socket, talk: talk, user: user} do
      Phoenix.PubSub.subscribe(Speechwave.PubSub, "slides:#{talk.slug}")
      {:ok, _, joined} = channel_join(socket, talk.slug, user.api_key)
      %{joined: joined, talk: talk}
    end

    test "broadcasts slide number to slides PubSub topic", %{joined: joined} do
      ref = push(joined, "slide_changed", %{"slide" => 5})
      assert_reply ref, :ok
      assert_receive %Phoenix.Socket.Broadcast{event: "slide_changed", payload: %{slide: 5}}, 500
    end

    test "broadcasts slide 0 so Participants reset to the general pool when presenting stops", %{
      joined: joined
    } do
      ref = push(joined, "slide_changed", %{"slide" => 0})
      assert_reply ref, :ok
      assert_receive %Phoenix.Socket.Broadcast{event: "slide_changed", payload: %{slide: 0}}, 500
    end
  end

  describe "Polls" do
    setup %{user: user, talk: talk} do
      {:ok, scope: Scope.for_user(user), poll: poll_fixture(talk)}
    end

    defp join_with(ctx, params) do
      {:ok, reply, channel} =
        subscribe_and_join(
          ctx.socket,
          "reactions:#{ctx.talk.slug}",
          Map.put(params, "api_key", ctx.user.api_key)
        )

      {reply, channel}
    end

    test "an extension that supports them gets the Talk's Polls when it joins", ctx do
      second = poll_fixture(ctx.talk)
      poll_fixture(talk_fixture(ctx.user))

      {reply, _} = join_with(ctx, %{"api_version" => 2, "supports" => ["polls"]})

      assert reply.polls == [
               %{id: ctx.poll.id, title: ctx.poll.title},
               %{id: second.id, title: second.title}
             ]
    end

    for version <- [1, 2] do
      test "on version #{version} it is told how often ✨ for first Votes can arrive", ctx do
        params = %{"api_version" => unquote(version), "supports" => ["polls"]}
        {reply, _} = join_with(ctx, params)
        assert reply.tuning.votes_interval_ms == 250
      end
    end

    test "it gets the full list again after every change", ctx do
      %{poll: %{id: id} = poll, scope: scope} = ctx
      join_with(ctx, %{"api_version" => 2, "supports" => ["polls"]})

      %{id: added_id} = poll_fixture(ctx.talk, %{title: "Added"})
      title = poll.title

      assert_push "polls_changed", %{
        polls: [%{id: ^id, title: ^title}, %{id: ^added_id, title: "Added"}]
      }

      options = Enum.map(poll.options, &%{"id" => &1.id})

      {:ok, _} =
        Speechwave.Polls.update_poll(scope, id, %{"title" => "Renamed", "options" => options})

      assert_push "polls_changed", %{
        polls: [%{id: ^id, title: "Renamed"}, %{id: ^added_id, title: "Added"}]
      }

      :ok = Speechwave.Polls.delete_poll(scope, id)
      assert_push "polls_changed", %{polls: [%{id: ^added_id, title: "Added"}]}
    end

    test "changes to another Talk's Polls aren't sent", ctx do
      join_with(ctx, %{"api_version" => 2, "supports" => ["polls"]})
      poll_fixture(talk_fixture(ctx.user))
      refute_push "polls_changed", _
    end

    for version <- [1, 2], supports <- [nil, [], "polls", ["other"]] do
      test "version #{version} declaring #{inspect(supports)} gets no Poll messages", ctx do
        supports = unquote(supports)
        params = %{"api_version" => unquote(version)}
        params = if supports, do: Map.put(params, "supports", supports), else: params

        {reply, channel} = join_with(ctx, params)
        refute Map.has_key?(reply, :polls)
        refute Map.has_key?(reply.tuning, :votes_interval_ms)

        poll_fixture(ctx.talk)
        refute_push "polls_changed", _

        # Reactions still reach it.
        SpeechwaveWeb.Endpoint.broadcast!(channel.topic, "new_reaction", %{emoji: "❤️"})
        assert_push "new_reaction", %{emoji: "❤️"}
      end
    end
  end
end
