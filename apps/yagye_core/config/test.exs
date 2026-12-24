import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :yagye_core, YagyeCore.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  database: "yagye_core_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :yagye_core, YagyeCoreWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "q/rDYHIazZmFN8hRrzRzdDGLnqXf3UW/fjoDnOEy7zThri8bRIISTSlsDDnrp0z0",
  server: false

# In test we don't send emails
config :yagye_core, YagyeCore.Mailer, adapter: Swoosh.Adapters.Test

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Oban — disable queues and plugins in tests; use Oban.Testing helpers instead
config :yagye_core, Oban, testing: :manual

# Use Mox mock adapter in tests — no real HTTP calls
config :yagye_core, :provider_adapter, YagyeCore.MockProviderAdapter

# No-op Kafka stub in tests — no Redpanda required
config :yagye_core, :kafka_producer, YagyeCore.Outbox.KafkaProducer.Stub
config :brod, clients: []

config :opentelemetry, traces_exporter: :none

# Req plugs — intercept HTTP calls in tests without a real network
config :yagye_core, :simulator_req_opts, plug: {Req.Test, :simulator_http}
config :yagye_core, :mtn_momo_req_opts, plug: {Req.Test, :mtn_momo_http}, retry: false
config :yagye_core, :flutterwave_req_opts, plug: {Req.Test, :flutterwave_http}, retry: false
config :yagye_core, :paystack_req_opts, plug: {Req.Test, :paystack_http}, retry: false
config :yagye_core, :stripe_req_opts, plug: {Req.Test, :stripe_http}, retry: false
config :yagye_core, :visa_direct_req_opts, plug: {Req.Test, :visa_direct_http}, retry: false
config :yagye_core, :visa_accept_req_opts, plug: {Req.Test, :visa_accept_http}, retry: false
config :yagye_core, :cybersource_req_opts, plug: {Req.Test, :cybersource_http}, retry: false
config :yagye_core, :scoring_req_opts, plug: YagyeCore.ScoringStub, retry: false

# Disable RabbitMQ connection in tests — no broker required
config :yagye_core, :enable_rabbitmq, false

# Pin business-day check to true in tests — settlement scheduler would skip on weekends otherwise
config :yagye_core, :always_business_day, true

# ExAws — stub HTTP so S3 writes succeed without a running Floci/S3 endpoint.
# Static credentials prevent ExAws from trying to hit EC2 metadata endpoints.
config :ex_aws,
  http_client: YagyeCore.ExAwsHttpStub,
  access_key_id: "test",
  secret_access_key: "test",
  region: "us-east-1"

# Internal service-to-service secrets — set here so AuthenticateInternal plug works in controller tests
System.put_env("CORE_PORTAL_SERVICE_SECRET", "test_portal_service_secret")
System.put_env("CORE_CHECKOUT_SERVICE_SECRET", "test_checkout_service_secret")
