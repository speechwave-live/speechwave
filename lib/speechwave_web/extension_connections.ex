defmodule SpeechwaveWeb.ExtensionConnections do
  @moduledoc """
  Which Chrome extensions are connected now, for each User, and whether they
  support Polls.

  Each connection is an entry in Phoenix Presence on the topic
  "speakers:<user id>". Presence removes the entry by itself when the
  connection's channel process exits, so nothing has to clean up.
  """
  alias SpeechwaveWeb.Presence

  @doc "Records the calling channel process as an extension connected to a Talk."
  def track(user, talk, supports_polls?) do
    # `self()` is the channel process, so each connection gets a distinct key.
    Presence.track(self(), topic(user), "conn:#{inspect(self())}", %{
      joined_at: System.system_time(:second),
      talk_id: talk.id,
      supports_polls: supports_polls?
    })
  end

  @doc "How many extensions a User has connected, across all their Talks."
  def count(user), do: user |> topic() |> Presence.list() |> map_size()

  @doc """
  Sends the calling process a `%Phoenix.Socket.Broadcast{event: "presence_diff"}`
  whenever one of the User's extensions connects or disconnects.
  """
  def subscribe(user), do: SpeechwaveWeb.Endpoint.subscribe(topic(user))

  @doc "Whether any extension connected to the Talk doesn't support Polls."
  def too_old_for_polls?(user, talk) do
    for({_key, %{metas: metas}} <- Presence.list(topic(user)), meta <- metas, do: meta)
    |> Enum.any?(&(&1.talk_id == talk.id and not &1.supports_polls))
  end

  defp topic(user), do: "speakers:#{user.id}"
end
