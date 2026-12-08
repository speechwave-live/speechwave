defmodule SpeechwaveWeb.UserLive.SignInTest do
  use SpeechwaveWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Speechwave.AccountsFixtures

  describe "consent checkbox" do
    test "renders unchecked consent checkbox", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/users/sign-in")

      assert has_element?(view, "#marketing-consent-checkbox")
      refute has_element?(view, "#marketing-consent-checkbox[checked]")
    end

    test "submitting with consent checked shows sign-in link sent confirmation", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/users/sign-in")

      view
      |> form("#sign-in-link-form", %{
        "user" => %{"email" => "test@example.com", "marketing_consent" => "true"}
      })
      |> render_submit()

      assert has_element?(view, "#sign-in-link-sent")
    end

    test "submitting without consent checked also shows confirmation", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/users/sign-in")

      view
      |> form("#sign-in-link-form", %{
        "user" => %{"email" => "test@example.com", "marketing_consent" => "false"}
      })
      |> render_submit()

      assert has_element?(view, "#sign-in-link-sent")
    end
  end

  describe "login page" do
    test "renders the sign-in link form", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/users/sign-in")
      assert has_element?(view, "#sign-in-link-form")
    end

    test "shows confirmation after email submit", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/users/sign-in")

      view
      |> form("#sign-in-link-form", %{"user" => %{"email" => "test@example.com"}})
      |> render_submit()

      assert has_element?(view, "#sign-in-link-sent")
    end

    test "sends a sign-in link for existing user", %{conn: conn} do
      user = user_fixture()

      {:ok, view, _html} = live(conn, ~p"/users/sign-in")

      view
      |> form("#sign-in-link-form", %{"user" => %{"email" => user.email}})
      |> render_submit()

      assert has_element?(view, "#sign-in-link-sent")

      assert Speechwave.Repo.get_by!(Speechwave.Accounts.UserToken, user_id: user.id).context ==
               "sign_in"
    end

    test "creates a new user and sends sign-in link for unknown email", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/users/sign-in")

      view
      |> form("#sign-in-link-form", %{"user" => %{"email" => "brandnew@example.com"}})
      |> render_submit()

      assert has_element?(view, "#sign-in-link-sent")
      user = Speechwave.Accounts.get_user_by_email("brandnew@example.com")
      assert user

      assert Speechwave.Repo.get_by!(Speechwave.Accounts.UserToken, user_id: user.id).context ==
               "sign_in"
    end
  end
end
