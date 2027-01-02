defmodule SpeechwaveWeb.DashboardLive do
  use SpeechwaveWeb, :live_view

  alias Speechwave.Plans
  alias Speechwave.Polls
  alias Speechwave.Talks
  alias Speechwave.Talks.Talk
  alias SpeechwaveWeb.ExtensionConnections

  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope
    user = scope.user

    if connected?(socket), do: ExtensionConnections.subscribe(user)

    {:ok,
     assign(socket,
       talks: Talks.list_talks(scope),
       form: to_form(Talk.changeset(%Talk{}, %{})),
       created_talk: nil,
       selected_talk: nil,
       selected_talk_url: nil,
       selected_qr_data_uri: nil,
       sessions: [],
       renaming_session_id: nil,
       rename_form: nil,
       full_session_count: Talks.count_full_sessions_this_month(scope),
       monthly_session_limit: Plans.limit(:full_sessions_per_month, user.plan),
       participant_limit: Plans.limit(:participant_limit, user.plan),
       qr_cache: %{},
       old_extension?: false
     )}
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  # One of the Speaker's Chrome extensions has connected or disconnected.
  def handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff"}, socket),
    do: {:noreply, assign_old_extension(socket)}

  def handle_event("validate", %{"talk" => attrs}, socket) do
    slug =
      if attrs["title"] != "" and attrs["slug"] == "" do
        Talks.generate_slug(attrs["title"])
      else
        attrs["slug"]
      end

    changeset = Talk.changeset(%Talk{}, Map.put(attrs, "slug", slug))
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"talk" => attrs}, socket) do
    scope = socket.assigns.current_scope

    case Talks.create_talk(scope, attrs) do
      {:ok, talk} ->
        url = talk_url(talk)
        qr = Speechwave.QRCode.to_data_uri(url)

        {:noreply,
         socket
         |> assign(
           created_talk: talk,
           talks: Talks.list_talks(scope),
           form: to_form(Talk.changeset(%Talk{}, %{})),
           selected_talk: talk,
           selected_talk_url: url,
           selected_qr_data_uri: qr,
           sessions: [],
           renaming_session_id: nil,
           rename_form: nil
         )
         |> assign_old_extension()}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  def handle_event("show_qr", %{"id" => id}, socket) do
    talk = Enum.find(socket.assigns.talks, &(&1.id == String.to_integer(id)))

    case talk do
      nil ->
        {:noreply, socket}

      talk ->
        url = talk_url(talk)
        {qr, qr_cache} = Speechwave.QRCode.cached_data_uri(socket.assigns.qr_cache, url)
        sessions = Talks.list_sessions(talk.id)

        {:noreply,
         socket
         |> assign(
           selected_talk: talk,
           selected_talk_url: url,
           selected_qr_data_uri: qr,
           qr_cache: qr_cache,
           sessions: sessions,
           renaming_session_id: nil,
           rename_form: nil
         )
         |> assign_old_extension()}
    end
  end

  def handle_event("delete_talk", %{"id" => id}, socket) do
    scope = socket.assigns.current_scope
    talk = Talks.get_talk!(scope, String.to_integer(id))
    {:ok, _} = Talks.delete_talk(talk)

    {:noreply,
     assign(socket,
       talks: Talks.list_talks(scope),
       selected_talk: nil,
       selected_talk_url: nil,
       selected_qr_data_uri: nil,
       sessions: [],
       renaming_session_id: nil,
       rename_form: nil
     )}
  end

  def handle_event("rename_session", %{"id" => id}, socket) do
    session = Talks.get_session!(String.to_integer(id))

    {:noreply,
     assign(socket,
       renaming_session_id: session.id,
       rename_form: to_form(%{"label" => session.label}, as: :rename)
     )}
  end

  def handle_event("cancel_rename", _params, socket) do
    {:noreply, assign(socket, renaming_session_id: nil, rename_form: nil)}
  end

  def handle_event("save_rename", %{"rename" => %{"label" => label}}, socket) do
    session = Talks.get_session!(socket.assigns.renaming_session_id)

    case Talks.rename_session(session, label) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(renaming_session_id: nil, rename_form: nil)
         |> assign(sessions: Talks.list_sessions(socket.assigns.selected_talk.id))}

      {:error, changeset} ->
        {:noreply, assign(socket, rename_form: to_form(changeset, action: :validate))}
    end
  end

  def handle_event("delete_session", %{"id" => id}, socket) do
    session = Talks.get_session!(String.to_integer(id))
    {:ok, _} = Talks.delete_session(session)
    {:noreply, assign(socket, sessions: Talks.list_sessions(socket.assigns.selected_talk.id))}
  end

  def handle_event("clipboard_copy", %{"message" => message}, socket) do
    {:noreply, put_flash(socket, :info, message)}
  end

  # Whether the selected Talk's panel warns that the connected Chrome extension
  # is too old for the Talk's Polls.
  defp assign_old_extension(%{assigns: %{selected_talk: nil}} = socket), do: socket

  defp assign_old_extension(socket) do
    %{current_scope: scope, selected_talk: talk} = socket.assigns

    assign(socket,
      old_extension?:
        ExtensionConnections.too_old_for_polls?(scope.user, talk) and
          Polls.list_polls(scope, talk.id) != []
    )
  end

  defp talk_url(talk), do: SpeechwaveWeb.Endpoint.url() <> "/t/#{talk.slug}"
end
