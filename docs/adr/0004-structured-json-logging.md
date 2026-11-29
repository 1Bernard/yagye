# ADR-0004: Structured JSON Logging via logger_json

**Date:** 2026-08-17
**Status:** Accepted

## Context

Yagye will run on AWS (ECS tasks behind an ALB). Logs are shipped to CloudWatch
Logs and queried via CloudWatch Insights or forwarded to a log aggregation tool.

Two logging approaches were considered:

**Option A — Default Elixir Logger (plain text)**: zero configuration. Produces
human-readable lines like `[info] GET /api/v1/payments`. Not machine-parseable;
CloudWatch Insights cannot filter or aggregate fields without fragile regex.

**Option B — Structured JSON logging**: every log line is a JSON object with
consistent keys (`level`, `message`, `timestamp`, `request_id`, etc.).
CloudWatch Insights can query `fields @message | filter level = "error"` and
aggregate by any key without parsing.

For Option B, two libraries exist in the Elixir ecosystem:
- `logger_json` — uses OTP's new `:logger` handler system (`:default_handler` +
  formatter callback). Actively maintained, supports OTP 26+.
- `ink` — older approach using the traditional `:logger` backend system.

## Decision

We use **`logger_json ~> 7.0`** in Elixir (`yagye_core`, `yagye_simulator`, `yagye_checkout`) with a custom formatter (`YagyeCore.Logger.JsonFormatter` / `YagyeSimulator.Logger.JsonFormatter` / `YagyeCheckout.Logger.JsonFormatter`) and a matching structured JSON logger in Rails (`yagye_portal`), enforcing a **unified JSON log schema across all 4 services**:

- **Top-level fields**: `time` (ISO-8601 UTC), `severity` (`info`, `warning`, `error`), `message`, `trace` (32-hex W3C OpenTelemetry trace ID), `span` (16-hex OpenTelemetry span ID), and `metadata`.
- **Nested `metadata` object**: `service` (`yagye_core`, `yagye_portal`, `yagye_simulator`, `yagye_checkout`), `environment`, `release`, `host`, `request_id`, `method`, `path`, `status`, `duration_ms`, `controller`, `action`, `merchant_code`, `mode`, plus domain-specific attributes.
- A custom plug (`YagyeCoreWeb.Plugs.CorrelationId` / `CorrelationIdMiddleware` in Rails) reads the `x-request-id` header and active OpenTelemetry span context (`trace_id`, `span_id`) into `Logger.metadata`, and W3C `traceparent` headers are propagated across synchronous HTTP calls and asynchronous Oban jobs (`PaymentDispatchWorker`, `RefundDispatchWorker`) to downstream services (`PspHttp` → `yagye_simulator`).

## Consequences

### Positive
- Every log line is a parseable JSON object; no regex required in CloudWatch Insights.
- `request_id` threads through every log line for a given HTTP request, making it
  trivial to reconstruct the full log trail for a single transaction.
- `logger_json` uses the OTP `:default_handler` system — the modern approach for
  OTP 26+. It composes cleanly with Elixir's `Logger` module.

### Negative / Trade-offs
- `logger_json` configures logging through `:default_handler`, not through the
  traditional `config :logger, metadata: [...]` key. Credo's
  `MissedMetadataKeyInLoggerConfig` check raises a false positive because it only
  understands the old format. The check is disabled in `.credo.exs` with an
  explanatory comment.
- Log output is not human-readable in development without a JSON pretty-printer
  (`mix phx.server | jq`). A dev-only formatter can be configured in `config/dev.exs`
  if this becomes friction.
- The `CorrelationId` plug must appear in the pipeline **after** `Plug.RequestId`
  sets the response header, or `request_id` will be nil.
