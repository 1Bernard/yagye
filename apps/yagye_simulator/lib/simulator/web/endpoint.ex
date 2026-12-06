defmodule Simulator.Web.Endpoint do
  use Phoenix.Endpoint, otp_app: :simulator

  @session_options [
    store: :cookie,
    key: "_simulator_key",
    signing_salt: Application.compile_env(:simulator, :session_signing_salt, "sim_session_v1_change_in_prod_xr9q"),
    same_site: "Lax"
  ]

  socket "/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]]

  plug Plug.Static, at: "/", from: {:simulator, "priv/static"}, gzip: false

  plug Plug.RequestId

  plug Plug.Telemetry,
    event_prefix: [:phoenix, :endpoint],
    log: {__MODULE__, :telemetry_log_level, []}

  plug Simulator.Web.Plugs.CorrelationId

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.Session, @session_options
  plug Simulator.Web.Router

  @doc false
  def telemetry_log_level(%{request_path: "/health"}), do: false
  def telemetry_log_level(_conn), do: :info
end
