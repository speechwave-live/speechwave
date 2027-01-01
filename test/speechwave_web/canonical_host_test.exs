defmodule SpeechwaveWeb.CanonicalHostTest do
  use SpeechwaveWeb.ConnCase, async: true

  # The test endpoint's own host is "localhost", so "www.localhost" stands in for
  # www.speechwave.live.

  test "the www address permanently redirects to the same path and query", %{conn: conn} do
    conn = get(%{conn | host: "www.localhost"}, "/t/my%20talk?a=1&b=two%20words")

    # The port depends on MIX_TEST_PARTITION, so only the base comes from the endpoint.
    assert redirected_to(conn, 308) ==
             SpeechwaveWeb.Endpoint.url() <> "/t/my%20talk?a=1&b=two%20words"
  end

  test "the www address redirects without adding a ? when there is no query", %{conn: conn} do
    conn = get(%{conn | host: "www.localhost"}, "/terms")

    assert redirected_to(conn, 308) == SpeechwaveWeb.Endpoint.url() <> "/terms"
  end

  test "static files are redirected from the www address too", %{conn: conn} do
    conn = get(%{conn | host: "www.localhost"}, "/robots.txt")

    assert redirected_to(conn, 308) == SpeechwaveWeb.Endpoint.url() <> "/robots.txt"
  end

  test "/health answers directly on any host", %{conn: conn} do
    for host <- ["localhost", "www.localhost", "10.0.0.1"] do
      assert %{conn | host: host} |> get("/health") |> response(200)
    end
  end

  test "other hosts are not redirected", %{conn: conn} do
    for host <- ["localhost", "speechwave.fly.dev"] do
      assert %{conn | host: host} |> get("/terms") |> html_response(200)
    end
  end
end
