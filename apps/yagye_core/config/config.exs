# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :elixir, :time_zone_database, Tzdata.TimeZoneDatabase

config :yagye_core,
  ecto_repos: [YagyeCore.Repo],
  generators: [timestamp_type: :utc_datetime, binary_id: true]

# Risk & ML scoring service (yagye_scoring FastAPI).
# Shadow mode by default — calls are made but results don't block payments.
# Flip RISK_ML_ENABLED=true and ROUTING_ML_ROLLOUT_PERCENT>0 to activate.
config :yagye_core, :scoring,
  service_url: System.get_env("SCORING_SERVICE_URL", "http://localhost:8001"),
  api_key: System.get_env("SCORING_API_KEY", ""),
  risk_ml_enabled: System.get_env("RISK_ML_ENABLED", "false") == "true",
  routing_ml_rollout_percent:
    String.to_integer(System.get_env("ROUTING_ML_ROLLOUT_PERCENT", "0")),
  # 200ms hard budget — never slow the payment path for ML
  timeout_ms: String.to_integer(System.get_env("SCORING_TIMEOUT_MS", "200"))

# Configures the endpoint
config :yagye_core, YagyeCoreWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [json: YagyeCoreWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: YagyeCore.PubSub,
  live_view: [signing_salt: "xZXQZzdj"]

# Configures the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :yagye_core, YagyeCore.Mailer, adapter: Swoosh.Adapters.Local

# Structured JSON logging. Static fields (service, environment, release, host)
# are injected as Erlang primary metadata at boot in runtime.exs so they appear
# on every log line without any per-process setup.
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
       :action,
       :merchant_code,
       :mode
     ]}

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Oban — PostgreSQL-backed job queue.
# Queues are defined here; workers are added as they are introduced.
# testing: Oban.Testing is used in tests instead of running real queues.
config :yagye_core,
  provider_adapter: YagyeCore.Payments.Adapters.SimulatorAdapter,
  kafka_producer: YagyeCore.Outbox.KafkaProducer,
  # 32-byte hex key for AES-256-GCM credential encryption. Override in prod via env.
  credential_encryption_key: "0000000000000000000000000000000000000000000000000000000000000001"

config :yagye_core, Oban,
  repo: YagyeCore.Repo,
  plugins: [
    Oban.Plugins.Pruner,
    {Oban.Plugins.Cron,
     crontab: [
       # Relay runs every minute; self-reschedules immediately on a full batch
       {"* * * * *", YagyeCore.Outbox.Workers.OutboxRelayWorker},
       # Daily metrics recomputed hourly
       {"0 * * * *", YagyeCore.Projections.Workers.DailyMetricsWorker},
       # Settlement scheduler runs hourly; cutoff check is inside the worker
       {"0 * * * *", YagyeCore.Settlement.Workers.SettlementSchedulerWorker},
       # Reserve release runs every 6 hours; batches up to 200 holds per run
       {"0 */6 * * *", YagyeCore.Reserves.Workers.ReserveReleaseWorker},
       # Auto-activate reserve policies whose 7-day notice window has elapsed
       {"0 * * * *", YagyeCore.Reserves.Workers.AutoActivateReserveWorker},
       # Expire timed-out checkout sessions every 15 minutes
       {"*/15 * * * *", YagyeCore.Checkout.Workers.CheckoutSessionExpiryWorker},
       # Recover processing-orphaned payments every 5 minutes
       {"*/5 * * * *", YagyeCore.Payments.Workers.StuckPaymentScannerWorker},
       # Fetch FX rates daily at 06:00 UTC (06:00 WAT — Ghana does not observe DST)
       {"0 6 * * *", YagyeCore.FX.Workers.FetchFxRatesWorker},
       # Escalate disputes past their evidence_due_at deadline daily at 03:00 UTC
       {"0 3 * * *", YagyeCore.Disputes.Workers.DisputeEscalationWorker},
       # Purge published outbox_messages older than 7 days at 02:00 UTC
       {"0 2 * * *", YagyeCore.Outbox.Workers.OutboxCleanupWorker},
       # Bronze ingestion: poll outbox every minute and write NDJSON to S3
       {"* * * * *", YagyeCore.DataLake.Workers.DataLakeIngestionWorker},
       # Provider health features → Redis every 2 min (feeds yagye_scoring routing model)
       {"*/2 * * * *", YagyeCore.Risk.Workers.ProviderHealthWorker},
       # Customer velocity features → Redis every 5 min (feeds yagye_scoring risk model)
       {"*/5 * * * *", YagyeCore.Risk.Workers.CustomerRiskWorker},
       # Merchant risk features → Redis every 5 min (feeds yagye_scoring risk model)
       {"*/5 * * * *", YagyeCore.Risk.Workers.MerchantRiskWorker},
       # Continuous ledger invariant & stuck-transit audit every 15 minutes
       {"*/15 * * * *", YagyeCore.Ledger.Workers.LedgerIntegrityWorker},
       # Apply scheduled platform default changes hourly
       {"0 * * * *", YagyeCore.Pricing.Workers.PricingPlanDefaultActivationWorker},
       # Recompute customer behavioural features nightly at 03:30 UTC
       {"30 3 * * *", YagyeCore.Customers.Workers.CustomerBehaviourRefreshWorker}
     ]}
  ],
  queues: [
    payments: 10,
    events: 5,
    projections: 10,
    webhooks: 5,
    settlement: 5,
    reconciliation: 3,
    reserves: 3,
    payouts: 5,
    compliance: 5,
    data_lake: 2,
    risk: 5
  ]

config :opentelemetry,
  span_processor: :batch,
  traces_exporter: :otlp,
  propagators: [:tracecontext, :baggage],
  resource: [service: [name: "yagye_core", version: "0.1.0"]]

# Data lake — Bronze bucket (Silver/Gold written by yagye_data Python ETL)
config :yagye_core, :data_lake,
  bronze_bucket: System.get_env("DATA_LAKE_BRONZE_BUCKET", "yagye-lake-raw")

# P21 — Document storage (KYB documents in S3 + KMS)
config :yagye_core, :document_store,
  bucket: System.get_env("KYB_S3_BUCKET", "yagye-kyb-documents"),
  upload_expiry_seconds: 900,
  download_expiry_seconds: 1800,
  kms_key_arn: nil,
  presigned_host_override: nil

config :yagye_core, :aml_provider, YagyeCore.Compliance.AmlProvider.Stub

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
