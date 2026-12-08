defmodule SpeechwaveWeb.UserLive.SignInSignInLinkCooldownTest do
  use SpeechwaveWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Ecto.Query

  alias Speechwave.Accounts
  alias Speechwave.Accounts.UserToken
  alias Speechwave.Repo

  @moduletag :capture_log

  setup do
    Application.put_env(:speechwave, :sign_in_link_cooldown_enabled, true)
    Speechwave.SignInLinkCooldown.clear()

    on_exit(fn ->
      Application.put_env(:speechwave, :sign_in_link_cooldown_enabled, false)
    end)

    :ok
  end

  # Test conns never carry forwarded-IP headers, so `client_ip` is always
  # `nil` here, exercising only the `is_nil(ip)` branch of
  # `maybe_send_sign_in_link/2` (the email-cooldown path). The IP-cooldown
  # branches are covered directly by test/speechwave/sign_in_link_cooldown_test.exs.
  test "applies the cooldown to a second sign-in link submission for the same email", %{
    conn: conn
  } do
    email = "cooldown-test@example.com"

    {:ok, view, _html} = live(conn, ~p"/users/sign-in")
    view |> form("#sign-in-link-form", %{"user" => %{"email" => email}}) |> render_submit()
    assert has_element?(view, "#sign-in-link-sent")

    {:ok, view2, _html} = live(conn, ~p"/users/sign-in")
    view2 |> form("#sign-in-link-form", %{"user" => %{"email" => email}}) |> render_submit()
    assert has_element?(view2, "#sign-in-link-sent")

    user = Accounts.get_user_by_email(email)

    login_token_count =
      Repo.aggregate(
        from(t in UserToken, where: t.user_id == ^user.id and t.context == "sign_in"),
        :count
      )

    assert login_token_count == 1
  end
end
