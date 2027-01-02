defmodule Speechwave.ParticipantKey do
  @moduledoc """
  The anonymous key stored with a Participant's Reactions and Votes.

  It is a keyed hash of the Session and the browser's UUID, never the UUID
  itself. Reloads within a Session give the same key, so distinct people can be
  counted and a Vote can be changed. In another Session the same browser gets an
  unrelated key, so nobody can be followed from one Session to the next.

  The Participant page's `participant_key` event and its JavaScript use the same
  name for the browser's UUID, which this module takes as `client_id`.
  """

  alias Plug.Crypto.KeyGenerator

  @doc """
  The key for `client_id` in a Session. `client_id` is the browser's UUID, or
  whatever else identifies the Participant if the browser sent none.

  Deriving the hashing key is deliberately slow (PBKDF2), and the secret and salt
  never change, so `cache: Plug.Keys` (an ETS table Plug provides) lets every
  tap after the first reuse it.
  """
  def derive(session_id, client_id) when is_binary(client_id) do
    key =
      KeyGenerator.generate(
        SpeechwaveWeb.Endpoint.config(:secret_key_base),
        # The salt keeps its original name: changing it would rehash the keys
        # of live sessions and double count their participants.
        "audience id",
        length: 32,
        cache: Plug.Keys
      )

    :crypto.mac(:hmac, :sha256, key, "#{session_id}:#{client_id}")
    |> Base.encode16(case: :lower)
  end
end
