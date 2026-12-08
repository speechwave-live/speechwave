defmodule SpeechwaveWeb.Admin.StatsLiveTest do
  use SpeechwaveWeb.ConnCase

  import Phoenix.LiveViewTest
  import Speechwave.AccountsFixtures

  alias Speechwave.DeletionLog

  test "redirects to login when logged out" do
    conn = build_conn()
    assert {:error, {:redirect, %{to: path}}} = live(conn, ~p"/admin/stats")
    assert path =~ "/users/sign-in"
  end

  test "redirects non-admin users to the home page" do
    user = user_fixture()
    conn = sign_in_user(build_conn(), user)

    assert {:error, {:redirect, %{to: path}}} = live(conn, ~p"/admin/stats")
    assert path == ~p"/"
  end

  test "admin users see all 11 stat cards with correct current values", %{conn: conn} do
    admin = admin_user_fixture()

    talk = Speechwave.TalksFixtures.talk_fixture(admin)
    Speechwave.TalksFixtures.session_fixture(talk)

    conn = sign_in_user(conn, admin)
    {:ok, view, _html} = live(conn, ~p"/admin/stats")

    for id <- ~w(
          stat-total-users stat-confirmed stat-unconfirmed stat-onboarding
          stat-suspicious stat-pro-signups stat-enterprise-signups
          stat-total-signups stat-talks stat-talks-with-sessions stat-sessions
        ) do
      assert has_element?(view, "##{id}"), "expected ##{id} to be rendered"
    end

    assert has_element?(view, "#stat-talks", "1")
    assert has_element?(view, "#stat-confirmed", "1")
  end

  test "each stat card renders an SVG trend chart", %{conn: conn} do
    admin = admin_user_fixture()
    conn = sign_in_user(conn, admin)

    {:ok, view, _html} = live(conn, ~p"/admin/stats")

    assert view
           |> element("#stat-total-users")
           |> render() =~ "<svg"
  end

  test "shows an Admin nav link for admin users", %{conn: conn} do
    admin = admin_user_fixture()
    conn = sign_in_user(conn, admin)

    {:ok, view, _html} = live(conn, ~p"/admin/stats")
    assert has_element?(view, "#admin-nav-link")
  end

  test "admin sees the consent export form", %{conn: conn} do
    conn = sign_in_user(conn, admin_user_fixture())
    {:ok, view, _html} = live(conn, ~p"/admin/stats")

    assert has_element?(view, "#consent-export")

    assert has_element?(
             view,
             ~s(#consent-export-form[action="/admin/consent-export"][method="get"])
           )

    assert has_element?(view, "#export-source")
    assert has_element?(view, "#export-from")
    assert has_element?(view, "#export-to")
    assert has_element?(view, "#consent-export-submit")
  end

  test "export source dropdown lists existing sources", %{conn: conn} do
    user = consented_user_fixture(%{source: "pricing_pro"})
    browser_session_fixture(user)

    conn = sign_in_user(conn, admin_user_fixture())
    {:ok, view, _html} = live(conn, ~p"/admin/stats")

    assert has_element?(view, "select#export-source")
    assert has_element?(view, ~s(#export-source option[value=""]))
    assert has_element?(view, ~s(#export-source option[value="pricing_pro"]))
    assert has_element?(view, "#export-source-hint")
  end

  describe "export date range" do
    test "defaults to one month ago through today", %{conn: conn} do
      today = Date.utc_today()
      month_ago = Date.shift(today, month: -1)

      conn = sign_in_user(conn, admin_user_fixture())
      {:ok, view, _html} = live(conn, ~p"/admin/stats")

      assert has_element?(view, ~s(#export-from[value="#{month_ago}"]))
      assert has_element?(view, ~s(#export-to[value="#{today}"]))
      assert has_element?(view, "#export-any-time")
      refute has_element?(view, "#export-any-time[checked]")
      refute has_element?(view, "#export-from[disabled]")
    end

    test "checking any time disables the dates and unchecking restores them", %{conn: conn} do
      conn = sign_in_user(conn, admin_user_fixture())
      {:ok, view, _html} = live(conn, ~p"/admin/stats")
      from = Date.shift(Date.utc_today(), month: -1)

      view |> form("#consent-export-form", export: %{any_time: "true"}) |> render_change()
      assert has_element?(view, "#export-any-time[checked]")
      assert has_element?(view, "#export-from[disabled]")
      assert has_element?(view, "#export-to[disabled]")

      # Unchecking submits no any_time key (and no dates, as they were disabled).
      render_change(view, "export_changed", %{"export" => %{"source" => ""}})
      refute has_element?(view, "#export-from[disabled]")
      assert has_element?(view, ~s(#export-from[value="#{from}"]))
    end
  end

  describe "suspicious deletions strip" do
    # The deletion log is one shared file, so these tests must not run async.
    setup %{conn: conn} do
      File.rm(DeletionLog.path())
      %{conn: sign_in_user(conn, admin_user_fixture())}
    end

    test "shows bars when the reaper has deleted suspicious users", %{conn: conn} do
      :ok = DeletionLog.record(1, :suspicious)

      {:ok, view, _html} = live(conn, ~p"/admin/stats")

      assert has_element?(
               view,
               ~s(#stat-suspicious #stat-suspicious-deletions[data-state="bars"])
             )

      assert has_element?(view, "#stat-suspicious-deletions", "1 in the last 30 days")
      assert has_element?(view, "#stat-suspicious-deletions svg")
    end

    test "says there were no deletions when there are none", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/admin/stats")

      assert has_element?(view, ~s(#stat-suspicious-deletions[data-state="empty"]))
      assert has_element?(view, "#stat-suspicious-deletions", "No deletions in the last 30 days")
      refute has_element?(view, "#stat-suspicious-deletions svg")
    end

    test "says there were no deletions when only self-service deletions exist", %{conn: conn} do
      :ok = DeletionLog.record(1, :self)

      {:ok, view, _html} = live(conn, ~p"/admin/stats")

      assert has_element?(view, ~s(#stat-suspicious-deletions[data-state="empty"]))
    end

    test "says there were no deletions when the only suspicious one is older than 30 days", %{
      conn: conn
    } do
      :ok = DeletionLog.record(1, :suspicious, DateTime.add(DateTime.utc_now(), -31, :day))

      {:ok, view, _html} = live(conn, ~p"/admin/stats")

      assert has_element?(view, ~s(#stat-suspicious-deletions[data-state="empty"]))
    end

    @tag :capture_log
    test "says the log could not be read, and still loads the page", %{conn: conn} do
      File.write!(DeletionLog.path(), "this is not a sqlite database")
      on_exit(fn -> File.rm(DeletionLog.path()) end)

      {:ok, view, _html} = live(conn, ~p"/admin/stats")

      assert has_element?(view, "#stat-suspicious")
      assert has_element?(view, ~s(#stat-suspicious-deletions[data-state="unavailable"]))
      assert has_element?(view, "#stat-suspicious-deletions", "Could not read the deletion log")
      refute has_element?(view, "#stat-suspicious-deletions svg")
      assert has_element?(view, "#stat-total-users")
    end

    test "no other card has a strip", %{conn: conn} do
      :ok = DeletionLog.record(1, :suspicious)

      {:ok, view, _html} = live(conn, ~p"/admin/stats")

      strips =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query(~s{[id$="-deletions"]})
        |> Enum.to_list()

      assert length(strips) == 1
      assert has_element?(view, "#stat-suspicious-deletions")
    end
  end
end
