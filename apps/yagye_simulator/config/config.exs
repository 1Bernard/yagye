import Config

config :simulator, Simulator.Repo,
  database: "gateway_simulator_#{config_env()}",
  username: System.get_env("PGUSER", "postgres"),
  password: System.get_env("PGPASSWORD", "postgres"),
  hostname: System.get_env("PGHOST", "localhost"),
  pool_size: 10

config :simulator, Simulator.Web.Endpoint,
  adapter: Bandit.PhoenixAdapter,
  http: [ip: {127, 0, 0, 1}, port: String.to_integer(System.get_env("SIMULATOR_PORT", "4100"))],
  server: true,
  secret_key_base: "dev_simulator_secret_key_base_REPLACE_IN_PROD_via_runtime_exs_min64chars!",
  live_view: [signing_salt: "GNLnV4OhGjoHTANi"],
  pubsub_server: Simulator.PubSub,
  render_errors: [
    formats: [json: Simulator.Web.ErrorJSON],
    layout: false
  ]

config :simulator, :ecto_repos, [Simulator.Repo]

# Session cookie signing salt — not secret (security comes from secret_key_base),
# but kept longer than the trivial "sim_salt" to prevent cross-app reuse.
config :simulator, session_signing_salt: "sim_session_v1_change_in_prod_xr9q"

config :simulator, Oban,
  repo: Simulator.Repo,
  queues: [webhooks: 5, wallet_prompts: 10]

config :logger, :default_handler,
  formatter:
    {LoggerJSON.Formatters.Basic,
     metadata: [
       :request_id,
       :trace,
       :span,
       :service,
       :environment,
       :release,
       :host,
       :method,
       :path,
       :status,
       :duration_ms,
       :controller,
       :action
     ]}

config :phoenix, :json_library, Jason

config :opentelemetry,
  span_processor: :batch,
  traces_exporter: :otlp,
  propagators: [:tracecontext, :baggage],
  resource: [service: [name: "yagye_simulator", version: "0.1.0"]]

import_config "#{config_env()}.exs"
