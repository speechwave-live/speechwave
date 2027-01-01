defmodule SpeechwaveWeb.CanonicalHost do
  @moduledoc """
  Sends visitors at the `www` address to the same page on the endpoint's own host
  (`PHX_HOST` in production).

  Sign-in cookies, OAuth callback addresses and LiveView connections all belong to
  that one host, so a page served at `www` would load but not work.

  Only `www.` plus the endpoint's host is redirected. Any other host, such as
  localhost or the app's fly.dev name, is left alone. `/health` is never redirected.
  """

  @behaviour Plug

  import Plug.Conn

  alias SpeechwaveWeb.Endpoint

  @impl true
  def init(opts), do: opts

  # Health checks need a direct answer, whatever host they use.
  @impl true
  def call(%{request_path: "/health"} = conn, _opts), do: conn

  def call(conn, _opts) do
    if conn.host == "www." <> Endpoint.host(), do: redirect_to_endpoint(conn), else: conn
  end

  defp redirect_to_endpoint(conn) do
    query = if conn.query_string == "", do: "", else: "?" <> conn.query_string

    # 308 is a permanent redirect that, unlike 301, keeps the request method.
    conn
    |> put_resp_header("location", Endpoint.url() <> conn.request_path <> query)
    |> send_resp(308, "")
    |> halt()
  end
end
