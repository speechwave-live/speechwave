defmodule SpeechwaveWeb.BrowserSessionControllerTest do
  use SpeechwaveWeb.ConnCase, async: true

  import Speechwave.AccountsFixtures

  alias Speechwave.Accounts

  setup do
    %{user: user_fixture()}
  end

  describe "sign_in_link/2" do
    test "logs in via valid token", %{conn: conn, user: user} do
      {token, _} = generate_user_sign_in_link_token(user)

      conn = get(conn, ~p"/users/sign-in-link/#{token}")

      assert redirected_to(conn) == ~p"/"
      assert get_session(conn, :user_token)
    end

    test "still accepts the legacy /users/magic_link path", %{conn: conn, user: user} do
      {token, _} = generate_user_sign_in_link_token(user)

      conn = get(conn, "/users/magic_link/#{token}")

      assert redirected_to(conn) == ~p"/"
      assert get_session(conn, :user_token)
    end

    test "redirects to login on invalid token", %{conn: conn} do
      conn = get(conn, ~p"/users/sign-in-link/invalid-token")

      assert redirected_to(conn) == ~p"/users/sign-in"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "invalid or has expired"
    end

    test "token is single-use — second use redirects to login", %{conn: conn, user: user} do
      {token, _} = generate_user_sign_in_link_token(user)

      get(conn, ~p"/users/sign-in-link/#{token}")
      conn2 = get(build_conn(), ~p"/users/sign-in-link/#{token}")

      assert redirected_to(conn2) == ~p"/users/sign-in"
      assert Phoenix.Flash.get(conn2.assigns.flash, :error) =~ "invalid or has expired"
    end

    test "malformed (non-base64) token redirects to login", %{conn: conn} do
      conn = get(conn, ~p"/users/sign-in-link/not!!valid!!base64")

      assert redirected_to(conn) == ~p"/users/sign-in"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "invalid or has expired"
    end
  end

  describe "oauth_authorize/2" do
    test "unknown provider redirects to login with error", %{conn: conn} do
      conn = get(conn, "/auth/notaprovider")

      assert redirected_to(conn) == ~p"/users/sign-in"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "not configured"
    end
  end

  describe "sign_in_link/2 with consent params" do
    setup do
      user = user_fixture()
      {token, _} = generate_user_sign_in_link_token(user)
      %{user: user, token: token}
    end

    test "grants consent with source 'login' when ?updates=true", %{
      conn: conn,
      user: user,
      token: token
    } do
      before = DateTime.utc_now() |> DateTime.truncate(:second)
      get(conn, ~p"/users/sign-in-link/#{token}?updates=true")

      consent = Accounts.get_consent(user, "marketing_email")
      assert consent
      assert consent.granted
      assert consent.source == "sign_in"
      assert DateTime.compare(consent.granted_at, before) in [:gt, :eq]
    end

    test "sets source to 'pricing_pro' when ?updates=true&notify=pro", %{
      conn: conn,
      user: user,
      token: token
    } do
      get(conn, ~p"/users/sign-in-link/#{token}?updates=true&notify=pro")

      consent = Accounts.get_consent(user, "marketing_email")
      assert consent.source == "pricing_pro"
    end

    test "shows plan-specific flash when ?notify present", %{conn: conn, token: token} do
      conn = get(conn, ~p"/users/sign-in-link/#{token}?updates=true&notify=pro")

      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Pro"
    end

    test "does not grant consent when ?updates absent", %{conn: conn, user: user, token: token} do
      get(conn, ~p"/users/sign-in-link/#{token}")

      refute Accounts.consented?(user, "marketing_email")
    end

    test "sets no flash when ?notify present but ?updates absent",
         %{conn: conn, token: token} do
      conn = get(conn, ~p"/users/sign-in-link/#{token}?notify=pro")

      assert Phoenix.Flash.get(conn.assigns.flash, :info) == nil
    end

    test "sets no flash on a plain sign-in link login", %{conn: conn, token: token} do
      conn = get(conn, ~p"/users/sign-in-link/#{token}")

      assert Phoenix.Flash.get(conn.assigns.flash, :info) == nil
    end

    test "preserves existing consent on login without ?updates", %{conn: conn} do
      user = consented_user_fixture()
      {token, _} = generate_user_sign_in_link_token(user)

      get(conn, ~p"/users/sign-in-link/#{token}")

      assert Accounts.consented?(user, "marketing_email")
    end
  end

  describe "deprecated pre-rename paths" do
    test "GET /users/log-in redirects to the sign-in page", %{conn: conn} do
      conn = get(conn, "/users/log-in")
      assert redirected_to(conn) == ~p"/users/sign-in"
    end

    test "DELETE /users/log-out still signs the user out", %{conn: conn, user: user} do
      conn = conn |> sign_in_user(user) |> delete("/users/log-out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
    end
  end

  describe "DELETE /users/sign-out" do
    test "signs the user out", %{conn: conn, user: user} do
      conn = conn |> sign_in_user(user) |> delete(~p"/users/sign-out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Signed out successfully"
    end

    test "succeeds even if the user is not signed in", %{conn: conn} do
      conn = delete(conn, ~p"/users/sign-out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Signed out successfully"
    end
  end
end
