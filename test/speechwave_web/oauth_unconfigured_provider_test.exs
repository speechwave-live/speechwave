defmodule SpeechwaveWeb.OAuthUnconfiguredProviderTest do
  @moduledoc """
  The sign-in page hides buttons for identity providers that aren't set up, but
  people can still open their addresses directly.

  Not async: these tests swap the global `:oauth_providers` config.
  """
  use SpeechwaveWeb.ConnCase, async: false

  setup do
    previous = Application.fetch_env(:speechwave, :oauth_providers)
    Application.put_env(:speechwave, :oauth_providers, [])

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:speechwave, :oauth_providers, value)
        :error -> Application.delete_env(:speechwave, :oauth_providers)
      end
    end)
  end

  for provider <- ~w[google microsoft github] do
    test "#{provider}: authorize redirects to the sign-in page with an error", %{conn: conn} do
      conn = get(conn, "/auth/#{unquote(provider)}")

      assert redirected_to(conn) == ~p"/users/sign-in"

      assert Phoenix.Flash.get(conn.assigns.flash, :error) ==
               "Authentication provider is not configured."
    end

    # The session data stands in for a sign-in that started before the
    # provider's settings were removed.
    test "#{provider}: callback redirects to the sign-in page with an error", %{conn: conn} do
      conn =
        conn
        |> init_test_session(assent_session_params: %{state: "test-state"})
        |> get("/auth/#{unquote(provider)}/callback?code=test-code&state=test-state")

      assert redirected_to(conn) == ~p"/users/sign-in"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Authentication failed"
      refute get_session(conn, :user_token)
    end
  end
end
