defmodule Simulator.Web.Plugs.AuthenticateAdmin do
  @moduledoc false

  import Plug.Conn
  import Phoenix.Controller, only: [text: 2]

  def init(opts), do: opts

  # When SIMULATOR_ADMIN_SECRET is not set (dev default), pass through freely.
  # When set, require HTTP Basic Auth with that value as the password.
  def call(conn, _opts) do
    case System.get_env("SIMULATOR_ADMIN_SECRET") do
      nil -> conn
      "" -> conn
      secret -> verify_basic_auth(conn, secret)
    end
  end

  defp verify_basic_auth(conn, secret) do
    with ["Basic " <> encoded] <- get_req_header(conn, "authorization"),
         {:ok, credentials} <- Base.decode64(encoded),
         [_user, pass] <- String.split(credentials, ":", parts: 2),
         true <- Plug.Crypto.secure_compare(pass, secret) do
      conn
    else
      _ -> unauthorized(conn)
    end
  end

  defp unauthorized(conn) do
    conn
    |> put_resp_header("www-authenticate", ~s(Basic realm="Simulator Admin"))
    |> put_status(401)
    |> text("Unauthorized")
    |> halt()
  end
end
