defmodule Speechwave.Accounts do
  @moduledoc """
  The Accounts context.
  """

  import Ecto.Query, warn: false
  require Logger

  alias Speechwave.DeletionLog
  alias Speechwave.Polls
  alias Speechwave.Repo
  alias Speechwave.Talks.Talk

  alias Speechwave.Accounts.{User, UserConsent, UserIdentity, UserNotifier, UserToken}

  ## Database getters

  @doc """
  Gets a user by email.

  ## Examples

      iex> get_user_by_email("foo@example.com")
      %User{}

      iex> get_user_by_email("unknown@example.com")
      nil

  """
  def get_user_by_email(email) when is_binary(email) do
    Repo.get_by(User, email: email)
  end

  @doc """
  Gets a user by API key.

  ## Examples

      iex> get_user_by_api_key("valid_key")
      %User{}

      iex> get_user_by_api_key("invalid_key")
      nil

  """
  def get_user_by_api_key(api_key) when is_binary(api_key) do
    Repo.get_by(User, api_key: api_key)
  end

  def get_user_by_api_key(_), do: nil

  @doc """
  Regenerates the API key for the given user.

  Returns `{:ok, updated_user}` on success.
  """
  def regenerate_api_key(%User{} = user) do
    new_key = :crypto.strong_rand_bytes(32) |> Base.encode16(case: :lower)

    user
    |> Ecto.Changeset.change(api_key: new_key)
    |> Repo.update()
  end

  @doc "Returns the consent record for the given user and type, or nil."
  def get_consent(%User{} = user, consent_type) do
    Repo.get_by(UserConsent, user_id: user.id, consent_type: consent_type)
  end

  @doc "Returns true if the user currently has active consent of the given type."
  def consented?(%User{} = user, consent_type) do
    case get_consent(user, consent_type) do
      %UserConsent{granted: true} -> true
      _ -> false
    end
  end

  @doc """
  Grants consent of the given type for the user.

  Idempotent: calling again with the same source is a no-op. Calling with a
  different source updates the source (e.g. upgrading from "sign_in" to
  "pricing_pro" when the user clicks Notify Me). Re-grants after revocation
  record a fresh `granted_at` timestamp.

  Options:
    - `:source` — where consent was collected; defaults to `"sign_in"`.
  """
  def grant_consent(%User{} = user, consent_type, opts \\ []) do
    source = Keyword.get(opts, :source, "sign_in")
    existing = get_consent(user, consent_type)

    cond do
      is_nil(existing) ->
        %UserConsent{user_id: user.id}
        |> UserConsent.changeset(%{
          consent_type: consent_type,
          granted: true,
          granted_at: DateTime.utc_now() |> DateTime.truncate(:second),
          source: source
        })
        |> Repo.insert()

      not existing.granted ->
        existing
        |> UserConsent.changeset(%{
          granted: true,
          granted_at: DateTime.utc_now() |> DateTime.truncate(:second),
          source: source,
          revoked_at: nil
        })
        |> Repo.update()

      existing.source == source ->
        {:ok, existing}

      true ->
        existing
        |> UserConsent.changeset(%{source: source})
        |> Repo.update()
    end
  end

  @doc """
  Revokes consent of the given type for the user.

  Records `revoked_at` for the audit trail but preserves `granted_at` so the
  original consent timestamp remains. Is a no-op (returns `{:ok, nil}`) if no
  consent record exists.
  """
  def revoke_consent(%User{} = user, consent_type) do
    case get_consent(user, consent_type) do
      nil ->
        {:ok, nil}

      %UserConsent{granted: false} = consent ->
        {:ok, consent}

      consent ->
        consent
        |> UserConsent.changeset(%{
          granted: false,
          revoked_at: DateTime.utc_now() |> DateTime.truncate(:second)
        })
        |> Repo.update()
    end
  end

  @doc """
  Gets a single user.

  Raises `Ecto.NoResultsError` if the User does not exist.

  ## Examples

      iex> get_user!(123)
      %User{}

      iex> get_user!(456)
      ** (Ecto.NoResultsError)

  """
  def get_user!(id), do: Repo.get!(User, id)

  ## Account deletion

  @doc """
  Whether this user may delete their own account. Admins may not, so the only
  admin cannot lock themselves out.
  """
  def can_delete_account?(%User{is_admin: admin?}), do: not admin?

  @doc """
  Whether `typed_email` is an acceptable confirmation for deleting `user`: the
  user may delete their account and the text equals their current email
  (surrounding whitespace is ignored, case matters). The one place this rule
  lives, for the Settings page and for `delete_account/2`.
  """
  def deletion_confirmed?(%User{} = user, typed_email) do
    can_delete_account?(user) and is_binary(typed_email) and
      String.trim(typed_email) == user.email
  end

  @doc """
  Permanently deletes the user's account and everything that belongs to it.

  The id is written to the deletion log first, so a failure leaves at worst a
  logged id for a user who still exists, which errs toward erasure. Talks,
  sessions, reactions, consents, identities and tokens go with the user
  through the `on_delete: :delete_all` foreign keys, so any new table that
  references `users` must cascade too (a test checks this).

  Deleting a user that is already gone is not an error.

  Returns `{:ok, %{user: user, browser_sessions: tokens}}` or
  `{:error, :admin | :confirmation_mismatch | :log_failed}`. The tokens are the
  Browser sessions the user had, captured before the delete removed them,
  so the caller can end their live connections (see
  `SpeechwaveWeb.UserAuth.disconnect_user/2`).
  """
  def delete_account(%User{} = user, typed_email) do
    cond do
      not can_delete_account?(user) -> {:error, :admin}
      not deletion_confirmed?(user, typed_email) -> {:error, :confirmation_mismatch}
      true -> erase_user(user, :self)
    end
  end

  # Log first, then delete, so a failure errs toward erasure (see the docs above).
  defp erase_user(user, source) do
    if Repo.exists?(from u in User, where: u.id == ^user.id) do
      case DeletionLog.record(user.id, source) do
        :ok ->
          DeletionLog.scrub_logging_errors()

          tokens =
            Repo.all(
              from t in UserToken, where: t.user_id == ^user.id and t.context == "browser_session"
            )

          talk_ids = Repo.all(from t in Talk, where: t.user_id == ^user.id, select: t.id)

          Repo.delete_all(from u in User, where: u.id == ^user.id)
          # Their Sessions are gone, so Participants' pages must close any Poll.
          Enum.each(talk_ids, &Polls.update_open_poll/1)
          {:ok, %{user: user, browser_sessions: tokens}}

        {:error, reason} ->
          Logger.error("[Accounts] Could not write deletion log: #{inspect(reason)}")
          {:error, :log_failed}
      end
    else
      # Already deleted (second tab, double submit): nothing to do or log.
      {:ok, %{user: user, browser_sessions: []}}
    end
  end

  @doc """
  Deletes every Suspicious user who has passed the retention age and returns
  how many were deleted.

  A Suspicious user is an Unconfirmed user (no `confirmed_at`), not an Admin,
  whose account is at least 3 days old. Speechwave deletes them once the
  account is older than `:suspicious_user_retention_days` (default 15).
  Confirmation happens the first time someone logs in with a link or an OAuth
  provider, so these accounts are almost always abandoned or created by bots.

  No confirmation step or warning email is needed: the user never proved they
  own the address, so there is nobody we could reliably warn, and an account
  that never signed in holds nothing worth keeping.

  Each user is erased independently with `erase_user/2`. One that cannot be
  erased (for example because the deletion log is unwritable) is skipped and
  logged, does not stop the others, and is retried on the next sweep. Only
  successful deletions are counted.
  """
  def delete_suspicious_users do
    days = Application.get_env(:speechwave, :suspicious_user_retention_days, 15)

    # `inserted_at` is a `:utc_datetime` column, so truncate to whole seconds.
    cutoff =
      DateTime.utc_now()
      |> DateTime.truncate(:second)
      |> DateTime.add(-days, :day)

    # In an Ecto query, `^` pins an outside value in, and `is_nil/1` becomes
    # SQL `IS NULL`.
    eligible = fn ->
      from u in User,
        where: is_nil(u.confirmed_at) and not u.is_admin and u.inserted_at < ^cutoff
    end

    ids = Repo.all(from u in eligible.(), select: u.id)

    # Enum.count/2 counts the items for which the function returns a truthy
    # value, so `{:error, :log_failed}` results are simply not counted.
    Enum.count(ids, fn id ->
      # Re-check the same predicates right before erasing, so a user who
      # confirmed since the id list was read is skipped. This narrows the race
      # but cannot close it; the guard must stay out of the DELETE itself, or
      # a live user's id could be logged.
      case Repo.one(from u in eligible.(), where: u.id == ^id) do
        nil -> false
        user -> match?({:ok, _}, erase_user(user, :suspicious))
      end
    end)
  end

  @doc """
  Deletes every user whose id is in the deletion log and returns how many were
  removed.

  Run this from the production console right after restoring `speechwave.db`
  from a backup and before the app takes traffic, so accounts deleted since
  the backup do not come back. `deletions.db` is not touched by a normal
  restore, so the log still knows about them.

  After restoring a whole Fly volume snapshot, `deletions.db` is rolled back
  too. Download `backup/deletions.db` from object storage first and pass its
  path in `extra_log_paths`: those ids are applied as well and also recorded in
  the live log with their original deletion times. A path that does not exist,
  or is not a deletion log, raises `ArgumentError`; a failed write to the live
  log raises `RuntimeError`.

  It also raises the `users` id sequence to at least the highest id seen.
  A restore rolls the sequence back to its value in the backup, and without
  this a new signup could be given an id that is in the log and be deleted by
  the next re-apply.
  """
  def reapply_recorded_deletions(extra_log_paths \\ []) do
    if not File.exists?(DeletionLog.path()) do
      Logger.warning(
        "[Accounts] No deletion log at #{DeletionLog.path()}; re-applying only the ids from extra logs"
      )
    end

    live_ids = DeletionLog.logged_ids()
    extra = extra_log_paths |> Enum.flat_map(&DeletionLog.entries/1) |> Enum.uniq_by(&elem(&1, 0))

    for {id, deleted_at, source} <- extra, id not in live_ids do
      DeletionLog.record(id, source, deleted_at) == :ok ||
        raise "Could not write user #{id} to the deletion log at #{DeletionLog.path()}"
    end

    ids = Enum.sort(Enum.uniq(live_ids ++ Enum.map(extra, &elem(&1, 0))))
    {count, _} = Repo.delete_all(from u in User, where: u.id in ^ids)
    raise_users_sequence(List.last(ids))
    count
  end

  # sqlite_sequence holds the last id AUTOINCREMENT handed out. A restore rolls
  # it back, so make sure it is at least `max_id`: first insert a row if the
  # table has none for users, then raise a lower value.
  defp raise_users_sequence(nil), do: :ok

  defp raise_users_sequence(max_id) do
    Repo.query!(
      "INSERT INTO sqlite_sequence (name, seq) SELECT 'users', ?1 WHERE NOT EXISTS (SELECT 1 FROM sqlite_sequence WHERE name = 'users')",
      [max_id]
    )

    Repo.query!("UPDATE sqlite_sequence SET seq = ?1 WHERE name = 'users' AND seq < ?1", [max_id])
    :ok
  end

  ## User creation

  @doc """
  Creates a user.

  ## Examples

      iex> create_user(%{field: value})
      {:ok, %User{}}

      iex> create_user(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_user(attrs) do
    %User{}
    |> User.email_changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Returns an existing user by email, or creates a new one.
  Used by the sign-in link flow so that submitting an email always succeeds.
  """
  def get_or_create_user_by_email(email) when is_binary(email) do
    case get_user_by_email(email) do
      nil -> create_user(%{email: email})
      user -> {:ok, user}
    end
  end

  @doc """
  Finds or creates a user from an OAuth provider callback.

  Looks up an existing identity by {provider, uid}. If found, returns the
  associated user. If not found, upserts a user by email and creates the
  identity record. Returns {:error, :email_not_verified} if the provider
  did not verify the email.
  """
  # Microsoft doesn't send email_verified; email comes from the optional "email" claim
  # or falls back to preferred_username (which is the account's email for personal accounts).
  def find_or_create_user_from_oauth("microsoft", %{"sub" => uid} = user_info) do
    email = user_info["email"] || user_info["preferred_username"]

    if is_nil(email) do
      {:error, :email_not_verified}
    else
      Repo.transaction(fn -> oauth_upsert("microsoft", uid, email) end)
    end
  end

  def find_or_create_user_from_oauth(provider, %{"sub" => uid, "email" => email} = user_info) do
    # Reject if explicitly false OR absent — a missing field is not the same as verified.
    if user_info["email_verified"] != true do
      {:error, :email_not_verified}
    else
      Repo.transaction(fn -> oauth_upsert(provider, uid, email) end)
    end
  end

  defp oauth_upsert(provider, uid, email) do
    case Repo.get_by(UserIdentity, provider: provider, uid: uid) do
      %UserIdentity{} = identity ->
        Repo.preload(identity, :user).user

      nil ->
        with {:ok, user} <- get_or_create_user_by_email(email),
             {:ok, _identity} <-
               %UserIdentity{}
               |> UserIdentity.changeset(%{provider: provider, uid: uid, user_id: user.id})
               |> Repo.insert() do
          user
        else
          {:error, reason} -> Repo.rollback(reason)
        end
    end
  end

  @doc "Returns all OAuth identities for the given user, ordered by provider then id."
  def list_user_identities(%User{} = user) do
    Repo.all(
      from(ui in UserIdentity,
        where: ui.user_id == ^user.id,
        order_by: [asc: ui.provider, asc: ui.id]
      )
    )
  end

  @doc "Returns the identity for a given provider and uid, or nil."
  def get_identity_by_provider_uid(provider, uid) do
    Repo.get_by(UserIdentity, provider: provider, uid: uid)
  end

  @doc "Deletes an OAuth identity."
  def delete_user_identity(%UserIdentity{} = identity) do
    Repo.delete(identity)
  end

  @doc """
  Links an OAuth identity directly to an existing user.
  Used by the settings connect flow where the signed-in user is already known.
  """
  def link_identity_to_user(%User{} = user, provider, uid) do
    %UserIdentity{}
    |> UserIdentity.changeset(%{provider: provider, uid: uid, user_id: user.id})
    |> Repo.insert()
  end

  ## Settings

  @doc """
  Checks whether the user is in sudo mode.

  The user is in sudo mode when the last authentication was done no further
  than 20 minutes ago. The limit can be given as second argument in minutes.
  """
  def sudo_mode?(user, minutes \\ -20)

  def sudo_mode?(%User{authenticated_at: ts}, minutes) when is_struct(ts, DateTime) do
    DateTime.after?(ts, DateTime.utc_now() |> DateTime.add(minutes, :minute))
  end

  def sudo_mode?(_user, _minutes), do: false

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user email.

  See `Speechwave.Accounts.User.email_changeset/3` for a list of supported options.

  ## Examples

      iex> change_user_email(user)
      %Ecto.Changeset{data: %User{}}

  """
  def change_user_email(user, attrs \\ %{}, opts \\ []) do
    User.email_changeset(user, attrs, opts)
  end

  @doc """
  Updates the user email using the given token.

  If the token matches, the user email is updated and the token is deleted.
  """
  def update_user_email(user, token) do
    context = "change:#{user.email}"

    Repo.transaction(fn ->
      with {:ok, query} <- UserToken.verify_change_email_token_query(token, context),
           %UserToken{sent_to: email} <- Repo.one(query),
           {:ok, updated_user} <- Repo.update(User.email_changeset(user, %{email: email})),
           {_count, _result} <-
             Repo.delete_all(from(UserToken, where: [user_id: ^user.id, context: ^context])) do
        updated_user
      else
        _ -> Repo.rollback(:transaction_aborted)
      end
    end)
  end

  ## Welcome banner

  @doc """
  Records that the user has seen the Welcome banner.

  Sets `welcomed_at` to the current time only if it is still `nil`. The
  `is_nil` guard lives in the UPDATE itself, so two concurrent callers keep
  whichever timestamp was written first. Returns the user reloaded from the
  database.
  """
  def mark_welcomed(%User{id: id}) do
    now = DateTime.utc_now(:second)

    Repo.update_all(from(u in User, where: u.id == ^id and is_nil(u.welcomed_at)),
      set: [welcomed_at: now]
    )

    {:ok, Repo.get!(User, id)}
  end

  ## Browser sessions

  @doc """
  Starts a Browser session for the user and returns its token.
  """
  def start_browser_session(user) do
    {token, user_token} = UserToken.build_browser_session(user)
    Repo.insert!(user_token)

    if is_nil(user.confirmed_at) do
      Repo.update_all(
        from(u in User, where: u.id == ^user.id and is_nil(u.confirmed_at)),
        set: [confirmed_at: DateTime.utc_now(:second)]
      )
    end

    token
  end

  @doc """
  Gets the user with the given signed token.

  If the token is valid `{user, token_inserted_at}` is returned, otherwise `nil` is returned.
  """
  def get_user_by_browser_session(token) do
    {:ok, query} = UserToken.verify_browser_session_query(token)
    Repo.one(query)
  end

  @doc """
  Logs the user in by sign-in link token. The token is single-use and deleted on success.
  """
  def redeem_sign_in_link(token) do
    case UserToken.verify_sign_in_link_token_query(token) do
      {:ok, query} ->
        case Repo.one(query) do
          {user, token_record} ->
            Repo.delete!(token_record)
            {:ok, {user, []}}

          nil ->
            {:error, :not_found}
        end

      :error ->
        {:error, :not_found}
    end
  end

  @doc ~S"""
  Delivers the update email instructions to the given user.

  ## Examples

      iex> deliver_user_update_email_instructions(user, current_email, &url(~p"/users/settings/confirm-email/#{&1}"))
      {:ok, %{to: ..., body: ...}}

  """
  def deliver_user_update_email_instructions(%User{} = user, current_email, update_email_url_fun)
      when is_function(update_email_url_fun, 1) do
    {encoded_token, user_token} = UserToken.build_email_token(user, "change:#{current_email}")

    Repo.insert!(user_token)
    UserNotifier.deliver_update_email_instructions(user, update_email_url_fun.(encoded_token))
  end

  @doc """
  Delivers the sign-in link instructions to the given user.
  """
  def deliver_sign_in_instructions(%User{} = user, sign_in_link_url_fun)
      when is_function(sign_in_link_url_fun, 1) do
    {encoded_token, user_token} = UserToken.build_email_token(user, "sign_in")
    Repo.insert!(user_token)
    UserNotifier.deliver_sign_in_instructions(user, sign_in_link_url_fun.(encoded_token))
  end

  @doc """
  Ends a Browser session by deleting its token.
  """
  def end_browser_session(token) do
    Repo.delete_all(from(UserToken, where: [token: ^token, context: "browser_session"]))
    :ok
  end

  @doc "Updates a user's plan. Called by Stripe webhooks or manually via seeds."
  def set_user_plan(%User{} = user, plan) do
    user
    |> User.plan_changeset(%{plan: plan})
    |> Repo.update()
  end

  @doc "Returns a changeset for a user's extension settings, for form rendering."
  def change_extension_settings(%User{} = user, attrs \\ %{}) do
    User.extension_settings_changeset(user, attrs)
  end

  @doc "Updates a user's extension settings (Reaction overlay size percent, fireworks toggle)."
  def update_extension_settings(%User{} = user, attrs) do
    user
    |> User.extension_settings_changeset(attrs)
    |> Repo.update()
  end
end
