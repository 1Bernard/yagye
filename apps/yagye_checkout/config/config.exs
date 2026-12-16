import Config

config :yagye_checkout, YagyeCheckoutWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [formats: [html: YagyeCheckoutWeb.ErrorHTML], layout: false],
  pubsub_server: YagyeCheckout.PubSub,
  live_view: [signing_salt: "yagye_checkout"]

config :logger, :default_handler,
  filters: [
    safe_message: {&YagyeCheckout.Logger.SafeMessageFilter.filter/2, nil}
  ],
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

config :opentelemetry,
  span_processor: :batch,
  traces_exporter: :otlp,
  propagators: [:tracecontext, :baggage],
  resource: [service: [name: "yagye_checkout", version: "0.1.0"]]

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
