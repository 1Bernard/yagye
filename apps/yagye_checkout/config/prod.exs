import Config

# Do not print debug messages in production
config :logger, level: :info

# SSL is configured in runtime.exs via DISABLE_FORCE_SSL — do not set force_ssl here.

# Runtime production configuration (env vars) is in config/runtime.exs.
