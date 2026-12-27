import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/yagye_core start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :yagye_core, YagyeCoreWeb.Endpoint, server: true
end

# Inject static fields into every log line via Erlang primary metadata.
# These appear in all structured JSON log output regardless of which process
# emits the log — no per-process Logger.metadata/1 call needed.
:logger.update_primary_config(%{
  metadata: %{
    service: "yagye_core",
    environment: config_env() |> to_string(),
    release: System.get_env("RELEASE_SHA", "local"),
    host: System.get_env("HOSTNAME", "localhost")
  }
})

# Checkout base URL — the public host that serves the hosted checkout pages.
# Override via CHECKOUT_BASE_URL in docker-compose / staging / production.
# Only applied when explicitly set — dev.exs owns the local default.
if url = System.get_env("CHECKOUT_BASE_URL") do
  config :yagye_core, checkout_base_url: url
  config :yagye_core, checkout_origins: [url]
end

# S3 endpoint override — applies in all environments (docker-compose Floci, CI, etc.).
# When AWS_S3_HOST is set, route ex_aws S3 calls to that host instead of real AWS.
# Unset in staging/production to use the real endpoint.
if s3_host = System.get_env("AWS_S3_HOST") do
  config :ex_aws, :s3,
    scheme: "http://",
    host: s3_host,
    port: String.to_integer(System.get_env("AWS_S3_PORT", "4566")),
    path_style_bucket: true
end

# Secrets Manager endpoint override — same pattern as S3 above.
# In docker-compose, AWS_SM_HOST=floci routes to Floci. Unset for real AWS.
if sm_host = System.get_env("AWS_SM_HOST") do
  config :ex_aws, :secretsmanager,
    scheme: "http://",
    host: sm_host,
    port: String.to_integer(System.get_env("AWS_SM_PORT", "4566"))
end

# KMS key ARN for KYB document SSE-KMS encryption — active in all environments where set.
# In dev (Docker), Floci provides KMS at the same 4566 port as S3; floci_init creates
# a key with alias/yagye-kyb-dev so the ARN below is deterministic.
# In prod, KYB_KMS_KEY_ARN points to a real AWS KMS key provisioned by Terraform.
if kms_arn = System.get_env("KYB_KMS_KEY_ARN") do
  config :yagye_core, :document_store, kms_key_arn: kms_arn
end

# OTLP traces override — dev.exs sets traces_exporter: :none to avoid noise when
# running natively. When OTEL_TRACES_ENABLED=true (set in docker-compose so Alloy
# is reachable), this runtime override wins and enables the OTLP exporter.
if System.get_env("OTEL_TRACES_ENABLED") == "true" do
  config :opentelemetry, traces_exporter: :otlp
end

if config_env() == :dev do
  System.put_env(
    "CORE_PORTAL_SERVICE_SECRET",
    System.get_env("CORE_PORTAL_SERVICE_SECRET", "dev_portal_service_secret_change_in_production")
  )

  System.put_env(
    "CORE_CHECKOUT_SERVICE_SECRET",
    System.get_env(
      "CORE_CHECKOUT_SERVICE_SECRET",
      "dev_checkout_service_secret_change_in_production"
    )
  )

  System.put_env(
    "CORE_LOAD_GEN_SERVICE_SECRET",
    System.get_env(
      "CORE_LOAD_GEN_SERVICE_SECRET",
      "dev_load_gen_service_secret_change_in_production"
    )
  )
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :yagye_core, YagyeCore.Repo,
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: 4,
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"
  port = String.to_integer(System.get_env("PORT") || "4000")

  config :yagye_core, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :yagye_core, YagyeCoreWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://hexdocs.pm/bandit/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0},
      port: port
    ],
    secret_key_base: secret_key_base

  # Enable HSTS/force-SSL only in real staging/prod.
  # Omitting it (or setting false) allows HTTP webhooks from the simulator in Docker dev.
  if System.get_env("FORCE_SSL") == "true" do
    config :yagye_core, YagyeCoreWeb.Endpoint, force_ssl: [hsts: true]
  end

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :yagye_core, YagyeCoreWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://hexdocs.pm/plug/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :yagye_core, YagyeCoreWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  config :ex_aws,
    access_key_id: [{:system, "AWS_ACCESS_KEY_ID"}],
    secret_access_key: [{:system, "AWS_SECRET_ACCESS_KEY"}],
    region: System.get_env("AWS_REGION", "us-east-1")

  kms_key_arn = System.get_env("KYB_KMS_KEY_ARN")

  config :yagye_core, :document_store,
    bucket: System.get_env("KYB_S3_BUCKET", "yagye-kyb-documents"),
    upload_expiry_seconds: 900,
    download_expiry_seconds: 1800,
    kms_key_arn: kms_key_arn,
    presigned_host_override: System.get_env("KYB_PRESIGNED_HOST")

  # AML provider — ComplyAdvantage in production by default.
  # Override with AML_PROVIDER_MODULE for staged rollouts or emergency fallback to Stub.
  aml_provider_mod =
    System.get_env(
      "AML_PROVIDER_MODULE",
      "YagyeCore.Compliance.AmlProvider.ComplyAdvantage"
    )

  # String.to_atom is safe here — the value comes from our own env var, not user input.
  config :yagye_core, :aml_provider, String.to_atom("Elixir." <> aml_provider_mod)

  # Simulator mode: set NATIVE_RAIL_ADAPTER_MODULE to override the global adapter.
  # Defaults to SimulatorAdapter so local Docker dev works without real PSP credentials.
  # Set to "YagyeCore.Payments.Adapters.MTNMomoAdapter" in real staging/production.
  native_rail_mod =
    System.get_env("NATIVE_RAIL_ADAPTER_MODULE", "YagyeCore.Payments.Adapters.SimulatorAdapter")

  # String.to_atom is safe here — the value comes from our own env var, not user input.
  config :yagye_core,
         :provider_adapter,
         String.to_atom("Elixir." <> native_rail_mod)

  config :yagye_core,
    rabbitmq_url: System.get_env("RABBITMQ_URL", "amqp://guest:guest@localhost:5672"),
    enable_rabbitmq: true

  kafka_endpoints =
    System.get_env("KAFKA_BOOTSTRAP_SERVERS", "localhost:19092")
    |> String.split(",")
    |> Enum.map(fn server ->
      [host, port] = server |> String.trim() |> String.split(":")
      {host, String.to_integer(port)}
    end)

  config :brod,
    clients: [
      yagye_kafka_client: [
        endpoints: kafka_endpoints,
        auto_start_producers: true
      ]
    ]

  # ## Configuring the mailer
  #
  # In production you need to configure the mailer to use a different adapter.
  # Here is an example configuration for Mailgun:
  #
  #     config :yagye_core, YagyeCore.Mailer,
  #       adapter: Swoosh.Adapters.Mailgun,
  #       api_key: System.get_env("MAILGUN_API_KEY"),
  #       domain: System.get_env("MAILGUN_DOMAIN")
  #
  # Most non-SMTP adapters require an API client. Swoosh supports Req, Hackney,
  # and Finch out-of-the-box. This configuration is typically done at
  # compile-time in your config/prod.exs:
  #
  #     config :swoosh, :api_client, Swoosh.ApiClient.Req
  #
  # See https://hexdocs.pm/swoosh/Swoosh.html#module-installation for details.
end
