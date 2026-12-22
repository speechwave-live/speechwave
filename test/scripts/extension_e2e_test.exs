defmodule Speechwave.Scripts.ExtensionE2eTest do
  # The Chrome extension's end-to-end suite runs these scripts with `mix run`
  # (tests/e2e/support/speechwave.js in speechwave-live/chrome-extension).
  # Running them here means a rename of a function they call fails this
  # repo's CI instead of breaking the extension suite unnoticed.
  #
  # Not async: the scripts read `System.argv/0`, which is global.
  use Speechwave.DataCase, async: false

  import ExUnit.CaptureIO

  alias Speechwave.{Accounts, Talks}

  @scripts_dir Path.expand("../../scripts/extension_e2e", __DIR__)

  # Runs a script the way `mix run <script> <args>` does, returning stdout.
  defp run_script(name, args) do
    previous_argv = System.argv()
    System.argv(args)

    try do
      capture_io(fn -> Code.eval_file(Path.join(@scripts_dir, name)) end)
    after
      System.argv(previous_argv)
    end
  end

  # Matches the pattern the cleanup script deletes, like the extension suite's
  # own manual-test-<timestamp>@example.com users.
  defp test_email, do: "manual-test-#{System.unique_integer([:positive])}@example.com"

  # Same parsing as the extension suite's parseKeyValueOutput.
  defp parse_key_value_output(output) do
    for line <- String.split(output, "\n"),
        [_, key, value] <- [Regex.run(~r/^(\w+)=(.*)$/, line)],
        into: %{},
        do: {key, value}
  end

  describe "seed_active_session.exs" do
    test "creates the user, a Talk and an Active session, and prints their ids" do
      email = test_email()

      fields = run_script("seed_active_session.exs", [email]) |> parse_key_value_output()

      assert fields["email"] == email
      user = Accounts.get_user_by_email(email)
      assert user

      talk = Talks.get_talk_by_slug(fields["talk_slug"])
      assert talk.user_id == user.id
      assert fields["talk_id"] == to_string(talk.id)

      session = Talks.get_active_session(talk.id)
      assert fields["session_id"] == to_string(session.id)
    end

    test "reuses an existing user" do
      email = test_email()
      {:ok, existing} = Accounts.get_or_create_user_by_email(email)

      fields = run_script("seed_active_session.exs", [email]) |> parse_key_value_output()

      assert Talks.get_talk_by_slug(fields["talk_slug"]).user_id == existing.id
    end
  end

  describe "cleanup_test_users.exs" do
    test "deletes only manual-test users, with their Talks, and prints the count" do
      seeded_email = test_email()
      fields = run_script("seed_active_session.exs", [seeded_email]) |> parse_key_value_output()
      {:ok, _} = Accounts.get_or_create_user_by_email("manual-test-2@example.com")
      {:ok, _} = Accounts.get_or_create_user_by_email("someone@example.com")
      {:ok, _} = Accounts.get_or_create_user_by_email("manual-test-3@elsewhere.com")

      output = run_script("cleanup_test_users.exs", [])

      assert output =~ "Deleted 2 manual-test user(s)."
      refute Accounts.get_user_by_email(seeded_email)
      refute Accounts.get_user_by_email("manual-test-2@example.com")
      refute Talks.get_talk_by_slug(fields["talk_slug"])
      assert Accounts.get_user_by_email("someone@example.com")
      assert Accounts.get_user_by_email("manual-test-3@elsewhere.com")
    end
  end
end
