# Payment Engine, Double-Entry Ledger & Event Architecture: The Complete Engineering Walkthrough

**Last updated:** 2026-11-28

![Yagye System Architecture & Data Flow Diagram](./yagye-system-architecture.svg)

> **Diagram Formats Available in [`docs/architecture/`](file:///Users/bernard/dev/yagye/docs/architecture):**
> - **Interactive Whiteboard Source:** [`yagye-system-architecture.excalidraw`](file:///Users/bernard/dev/yagye/docs/architecture/yagye-system-architecture.excalidraw) *(open in [excalidraw.com](https://excalidraw.com) or the VS Code / Cursor Excalidraw extension)*
> - **Infinite-Resolution Vector:** [`yagye-system-architecture.svg`](file:///Users/bernard/dev/yagye/docs/architecture/yagye-system-architecture.svg)
> - **High-DPI 4K Raster (6800×4640):** [`yagye-system-architecture.png`](file:///Users/bernard/dev/yagye/docs/architecture/yagye-system-architecture.png)
> - **Print / Slide-Deck Vector PDF:** [`yagye-system-architecture.pdf`](file:///Users/bernard/dev/yagye/docs/architecture/yagye-system-architecture.pdf)

---

## Philosophy of This Architecture

Moving money at scale requires solving three problems simultaneously:
1. **Data Consistency & Conservation of Money:** Never losing a financial movement, never charging a payer twice, never paying out twice, and proving mathematically where every minor unit (pesewa/cent) sits at any microsecond.
2. **Fault Isolation Under Partial Failure:** External telecom rails (Mobile Money USSD), card networks, bank wires, and merchant webhook servers fail, time out, or return ambiguous states every day. An external timeout or a slow downstream consumer must never corrupt core accounting state or block payment latency.
3. **Auditability & Self-Healing Verification:** Every balance must be reconstructible from an immutable append-only log, every high-risk operation must enforce Segregation of Duties (Maker-Checker) at the storage layer, and continuous automated watchdogs must verify that temporary transit accounts return to zero.

This document walks through the **5 architectural zones**, **16 numbered steps (`①`–`⑯`)**, and **3 Proof Cards (`A`, `B`, `C`)** on the diagram above. Every concept is presented as a **stack-agnostic systems engineering pattern**—explaining *the problem*, *why naive designs fail*, *the invariant we enforce*, and *the edge cases we catch*—so it can be implemented in any language or database stack.

---

## Proof Card A · The Bitemporal Double-Entry Ledger & Transit Invariants

### Why Running Balances Fail Audits
A naive payment system stores a mutable `balance` column on a `merchants` table (`UPDATE merchants SET balance = balance + 9750`). When a concurrency bug, a partial retry, or a fee-calculation defect corrupts that number, **the history is gone**—you cannot prove how the balance reached its current value.

In a **double-entry ledger**, every financial movement is recorded as a balanced pair (or set) of debit and credit postings inside an immutable entry. Money is neither created nor destroyed; it only moves between accounts.

### Five Core Ledger Engineering Decisions

1. **64-Bit Integer Minor Units & Largest-Remainder Allocation:**
   - IEEE-754 floating-point cannot represent `0.1 + 0.2` exactly in binary. All monetary amounts are stored as 64-bit signed integers (`bigint`) in minor units (`GHS 100.00 = 10000 pesewas`, `USD 1.99 = 199 cents`).
   - When splitting an amount across multiple recipients (e.g., marketplace split rules or proportional fee reversals) where division leaves a remainder, we use the **largest-remainder allocation algorithm** so the distributed shares always sum to the exact original integer total.
2. **Database-Enforced Sum-Zero & Append-Only Invariants:**
   - The `ledger_postings` table revokes `UPDATE` and `DELETE` privileges (and blocks mutations via trigger).
   - A `DEFERRABLE INITIALLY DEFERRED` constraint trigger runs at transaction `COMMIT` time and asserts:
     $$\sum_{\text{entry}} \text{debits} - \sum_{\text{entry}} \text{credits} = 0$$
   - Even raw SQL executed in a console or migration cannot commit an unbalanced entry.
3. **Bitemporal Accounting (`effective_at` vs. `recorded_at`):**
   - Every row in `ledger_entries` records two timestamps:
     - `effective_at` — when the financial event occurred in the real world (e.g., when the customer completed the mobile money payment yesterday at `23:58`).
     - `recorded_at` — when our database learned about and committed the entry (e.g., when a delayed provider reconciliation poll resolved today at `00:14`).
   - This allows late-arriving confirmations to be booked into the correct financial period without mutating closed historical snapshots.
4. **Dense `bigserial` Watermarking on Materialized Balances (`ledger_balances`):**
   - While all external entities use time-ordered prefixed UUIDv7 (`pay_018e...`, `mch_018e...`), `ledger_postings.id` deliberately uses a dense sequential `bigserial` integer.
   - Why? Because `ledger_balances` (our fast read cache) stores `last_posting_id`. If `last_posting_id = 4820`, the cached `balance` is provably equal to `SUM(postings WHERE id <= 4820)`. A UUID or timestamp watermark cannot prove dense completeness within the same millisecond.
5. **The "Transit Back-to-Zero" Rule & Compensating Reversals:**
   - Whenever funds are halfway through a multi-step asynchronous flow—an approved settlement batch awaiting bank wire confirmation (`settlement_approved`), an in-flight merchant payout (`payout_transit`), or a buyer-trust checkout hold (`escrow_held`)—the funds move out of `merchant_payable` into a dedicated **transit account**.
   - **Invariant:** Every transit account must return to `0` when the flow completes.
   - If the flow succeeds, the transit account is debited against the external float/pending account (`settlement_pending` or `yagye_float`).
   - If the flow fails (a payout is returned by the receiving bank, or an approved settlement batch is rejected / exhausts dispatch retries), we never delete the original entry—we append a compensating reversal entry (`payout_reversed` or `batch_reversed`, setting `reverses_entry_id`) that debits the transit account back to `0` and credits `merchant_payable`.

---

## Zone 1 · Ingress Surfaces, Zero-Trust Boundary & Idempotency Gateway (Steps `①`–`③`)

### Step `①` — Multi-Surface Ingress & Stateless Checkout DMZ Isolation
The system exposes three distinct ingress surfaces, each isolated by its trust boundary:
- **`1A` Merchant Backend API (`/v1/*`):** Server-to-server calls authenticated via mode-aware secret bearer tokens (`ysk_test_...`, `ysk_live_...`).
- **`1B` Hosted Checkout & Payment Links (`yagye_checkout`):** A public-facing web application where end-customers pay invoices or payment links.
  - **Architectural Decision (Zero-DB DMZ):** The public checkout application has **zero database credentials** and cannot query `core_db` directly. It communicates with the core engine exclusively through narrow internal endpoints (`/internal/checkout/*`) using short-lived session tokens. If the public web tier is ever compromised, the attacker has no SQL path to the ledger, API keys, or merchant PII.
- **`1C` Merchant & Ops Portal (`yagye_portal`):** A CQRS dashboard application that reads exclusively from its own denormalized read database (`portal_db`) and dispatches state-mutating commands to Core over `/internal/*` authenticated by a shared service token and Pundit role-based access controls.

### Step `②` — Constant-Time Prefix Auth, Rate Limiting & Structural Mode Isolation
Before a request touches any domain logic, it passes through four gateway plugs:
1. **W3C Trace & Audit Log:** Extracts or generates a W3C `traceparent` and `x-request-id`, binds them to logger metadata, and writes an immutable `api_requests` audit record.
2. **Distributed Sliding-Window Rate Limiter:** Backed by Redis atomic counters keyed on `(merchant_id, route)` so rate limits hold accurately across horizontally scaled API nodes.
3. **Constant-Time Prefix Authentication (`Merchants.authenticate/1`):**
   - **Why not Argon2/bcrypt on every API call?** Password hashers like Argon2 are designed to turn low-entropy human passwords into 200ms computations. However, a machine-generated API key (`ysk_live_<32-cryptographic-random-bytes>`) has **256 bits of entropy**—brute-forcing $2^{256}$ possibilities is physically impossible, so Argon2 only adds 200ms of latency per payment and creates a CPU denial-of-service vector.
   - **How it works:** We slice the first 24 characters (`key_prefix`) for an $O(1)$ B-tree index lookup in `api_keys`, and unconditionally compute `SHA-256(raw_key)` *before* branching on the lookup result. Whether the prefix is found or not, the same hash work is performed, and `Plug.Crypto.secure_compare/2` verifies the digest in constant time—preventing timing side-channels and prefix enumeration at sub-millisecond speed.
4. **Structural Mode Enforcement (`VerifyMode` & `Authorize`):**
   - Every API key carries its target `mode` (`:simulation`, `:sandbox`, or `:live`).
   - `VerifyMode` checks the `merchant_modes` table to confirm the merchant has been granted that mode. `:live` mode is structurally unreachable until the merchant completes Tier-3 KYB approval (including the 25% Beneficial Owner AML screening threshold).

### Step `③` — The 3-State Idempotency & Payload Fingerprint Gate (Proof Card B.1)
In mobile and web payments, network drops are normal. When a client retries `POST /v1/payments` with `Idempotency-Key: abc-123`, a naive key-value cache fails in two ways:
- **Failure Mode 1 (Concurrent Race):** Two identical requests arrive 5ms apart on different nodes before the first finishes. Both miss the cache and both charge the customer.
- **Failure Mode 2 (Accidental Key Reuse):** A buggy client reuses `Idempotency-Key: abc-123` for a *different* customer or amount.

**Our 3-State Idempotency State Machine (`idempotency_keys` table):**
1. Compute `request_params_hash = SHA-256(canonical_request_body)`.
2. Execute an atomic `INSERT INTO idempotency_keys (merchant_id, key, request_params_hash, status = 'started') ON CONFLICT DO NOTHING`, followed by a row read.
3. Evaluate four deterministic cases:
   - **Hash Mismatch (`existing.hash != current.hash`):** Reject immediately with `422 Unprocessable Entity`.
   - **In-Flight Concurrent Duplicate (`status == 'started'`):** Reject the racing second request with `409 Conflict` (`Retry-After: 1`)—it never reaches the payment provider.
   - **Already Succeeded (`status == 'completed'`):** Return the stored `response_code` and `response_body` verbatim without re-executing business logic.
   - **Previous Transient System Failure (`status == 'failed'`):** Compare-and-swap `status` back to `'started'` and allow a clean retry.

---

## Zone 2 · The Atomic Core Write Boundary & Double-Entry Ledger (Steps `④`–`⑤`)

### Step `④` — The 4-Way Atomic Commit (Eliminating the Dual-Write Problem)
A classic distributed systems failure occurs when a service commits a database change and then tries to publish a message to Kafka/RabbitMQ or enqueue a background job in Redis. If the process crashes between the database commit and the network call, the payment is stuck forever with no background job and no downstream event.

We eliminate dual-writes by storing **domain state**, **double-entry ledger postings**, **the transactional outbox**, and **the background job queue (`oban_jobs`)** in the same PostgreSQL database and committing all four inside a single `Ecto.Multi` ACID transaction:

```
BEGIN;
  1. UPDATE payments SET state = 'succeeded', aggregate_version = aggregate_version + 1 ...;
  2. INSERT INTO ledger_entries ...;
     INSERT INTO ledger_postings (debit) ...;
     INSERT INTO ledger_postings (credit) ...;
     INSERT INTO ledger_balances ... ON CONFLICT (account_id) DO UPDATE ...;
  3. INSERT INTO outbox_messages (event_id, event_type, aggregate_version, envelope) ...;
  4. INSERT INTO oban_jobs (queue, worker, args_with_traceparent) ...;
COMMIT;
```

Either all four facts exist in the universe together, or none of them exist.

### Step `⑤` — Double-Entry Account Topology & Compensating Flows
The ledger (`YagyeCore.Ledger`) partitions money across **10 account types**, each with explicit `allows_negative` constraints:

| Account Type | Normal Balance | `allows_negative` | Engineering Role |
| :--- | :--- | :--- | :--- |
| `settlement_pending` | Debit | `true` | Receivable from external PSP/MNO awaiting bank settlement |
| `merchant_payable` | Credit | `false` | Net liquid liability owed to the merchant (cannot go negative) |
| `processing_revenue` | Credit | `true` | Platform fee revenue earned on transactions |
| `merchant_reserve` | Credit | `false` | Rolling risk reserve withheld for $N$ days |
| `reserve_recovery` | Debit | `true` | Offset account paired with `merchant_reserve` |
| `escrow_held` | Credit | `false` | Funds locked in buyer-trust escrow until delivery confirmation |
| `settlement_approved` | Credit | `false` | **Transit account** for an SoD-approved settlement batch awaiting wire dispatch |
| `payout_transit` | Credit | `false` | **Transit account** for an in-flight merchant payout |
| `yagye_float` | Debit/Credit | `true` | External bank/mobile-money float account |
| `reconciliation_suspense` | Debit/Credit | `true` | Holding account for external reconciliation discrepancies |

**Idempotent Entry Guard (`Ledger.post_double_entry/1`):**
Every ledger operation passes `(source_type, source_id, entry_type)` to `find_or_create_entry/1`. If an `Entry` already has `Posting` rows attached (for example, during an idempotent retry), the engine returns those existing postings immediately without inserting duplicate postings or re-incrementing `ledger_balances`.

---

## Zone 3 · Smart Routing, Fail-Open ML Scoring, Rail Dispatch & Timeout Recovery (Steps `⑥`–`⑧`)

### Step `⑥` — Smart Routing, Per-Provider Circuit Breaker & Fail-Open ML Scoring
When the background worker (`PaymentDispatchWorker`) picks up a payment job (via `SELECT ... FOR UPDATE SKIP LOCKED`), it must choose the optimal payment rail and assess fraud risk:
1. **Deterministic Rail Resolution:** Mobile Money MSISDNs map deterministically to their telecom carrier network (MTN, Telecel, AirtelTigo), while card and bank payments evaluate merchant-specific orchestration rules first and platform-wide rules second.
2. **Real-Time ONNX ML Enrichment with a 150ms Hard Timeout (`yagye_scoring`):**
   - Core queries the scoring service for real-time provider success probability (`/score/routing`), transaction fraud risk (`/score/risk`), and velocity anomaly detection (`/score/velocity`).
   - **The Fail-Open Invariant:** An ML scoring microservice must *never* become a single point of failure for revenue. If `yagye_scoring` takes longer than **150ms** or is unreachable, Core aborts the scoring call and falls back transparently to deterministic rule-based routing and velocity checks.
3. **Per-Provider Circuit Breaker:**
   - Tracks provider health over a rolling 15-minute window. If a provider produces 5 consecutive `indeterminate` timeout outcomes, its circuit trips **Open** for 5 minutes (fast-failing or routing around degraded aggregators), then enters **Half-Open** to probe a single transaction.

### Step `⑦` — External Rail Dispatch & The "Indeterminate 30s Timeout" Paradox (Proof Card C.1)
This is the single most critical failure mode in emerging-market payment systems:
1. Core sends `POST /charge` to a Mobile Money operator with `X-Reference-Id: <attempt.idempotency_token>`.
2. The operator sends a USSD push prompt to the customer's phone.
3. The customer enters their PIN and approves the deduction, **but the operator's HTTP response or webhook times out after 30 seconds**.

**Why naive systems fail:** If you treat an HTTP timeout as a failure and transition the payment to `failed`, the merchant tells the customer to try again—charging the customer a second time.

**How our architecture solves it:**
- Before making any outbound HTTP call, `PaymentDispatchWorker` checks if a `submitted` attempt already exists for the payment (so an Oban job retry never fires a second charge).
- On a 30s timeout or HTTP 502/503, the error is classified as `error_class: :indeterminate` and the attempt transitions to **`resolution_pending`** (never `failed`).
- `ReconciliationWorker` polls the provider's status API (`GET /status/<idempotency_token>`) on an exponential schedule (`+15m → +30m → +2h → +8h → ...`):
  - If the provider confirms **SUCCESSFUL**: we execute a **late booking** (transitioning the payment to `succeeded`, posting the double-entry ledger rows with bitemporal timestamps, and emitting `payment.succeeded`).
  - If the provider confirms **FAILED** or **404 Not Found**: we safely transition the payment to `failed` or `timed_out`.
  - If unresolved after 7 days: the attempt is marked `abandoned` and triggers an operations escalation alert.

### Step `⑧` — Inbound Provider Webhooks & The `Always-200-After-Persist` Rule
When an external provider (or `yagye_simulator`, our full behavioral twin in `:simulation` mode) posts an asynchronous callback to `/provider-webhooks/:provider_code`:
1. We verify the raw-body cryptographic HMAC-SHA256 signature using either the platform secret (Model A native rail) or the merchant's Vault-encrypted credential (Model B external PSP).
2. We normalize the provider payload and look up the `payment_attempt`. If the attempt is already `succeeded`, we return `200 OK` immediately (idempotent no-op).
3. Otherwise, we execute the Step `④` 4-way atomic commit (payment state transition + `payment_received` & `fee_charged` ledger entries + `payment.succeeded` outbox event) and return `200 OK`.

---

## Zone 4 · Dual-Broker Event Topology, CQRS Projections & Outbound Webhooks (Steps `⑨`–`⑩`)

### Step `⑨` — Why We Use Two Distinct Messaging Paradigms (Ordered Log vs. Work Queue)
`OutboxRelayWorker` polls `outbox_messages WHERE published_at IS NULL ORDER BY id ASC` (using the sequential `bigserial` primary key index) and routes events to **two different brokers** based on their architectural requirements:

| Requirement | Internal Domain Events (`Core → Portal CQRS`) | Outbound Merchant Webhooks (`Core → Merchant Servers`) |
| :--- | :--- | :--- |
| **Ordering Guarantee** | **Strict per-merchant causal ordering required:** `payment.succeeded` (v2) must arrive before `payment.refunded` (v3). | **Isolation required over ordering:** Merchant A's broken/500-error server must never delay Merchant B's webhooks. |
| **Broker Paradigm** | **Partitioned Log (Redpanda / Kafka)** partitioned by `merchant_id`. | **Competing-Consumer Queue (RabbitMQ + Broadway)** paired with **Oban Scheduled Retries**. |
| **Failure / Backpressure** | Consumers advance partition offset only after idempotent DB commit; log can be replayed from offset 0. | Fast-path Broadway workers (`5s` HTTP timeout) always ACK RabbitMQ; failures schedule an Oban retry (`10s → 60s → 10m → 1h`, max 5 attempts). |
| **Circuit Breaking** | Handled via consumer lag SLO alerts. | **Auto-suspension at 50 consecutive failures:** sets `active = false, disabled_at = now()` on the endpoint until the merchant fixes their server. |

Every outbound webhook delivery attempt (whether `delivered`, `failed`, or `exhausted`) also emits a `webhook.delivery.attempted` event back through the outbox into Redpanda so the merchant's Developer Console in the Portal displays the exact HTTP status, latency (`duration_ms`), request headers, and response body in real time—with one-click manual replay.

### Step `⑩` — Effectively-Once CQRS Read Projections (Proof Card B.2)
Because Redpanda/Kafka guarantees **at-least-once** delivery, a consumer crash before offset commit will redeliver the same event. The Portal (`yagye_portal`) turns at-least-once delivery into **effectively-once** database state in `portal_db` by pairing an Anti-Corruption Layer (`ACL::CorePaymentEvent`, etc.) with two mathematical idempotency strategies:

1. **Strategy A — Monotonic Version Fencing (for Entity State Tables):**
   - Used for `portal_payments`, `portal_settlements`, `portal_disputes`, `portal_payouts`, and `portal_webhook_endpoints`.
   - Every upsert includes a version guard:
     ```sql
     INSERT INTO portal_payments (public_id, state, aggregate_version, ...)
     VALUES ($1, $2, $3, ...)
     ON CONFLICT (public_id) DO UPDATE
       SET state = EXCLUDED.state,
           aggregate_version = EXCLUDED.aggregate_version
       WHERE portal_payments.aggregate_version < EXCLUDED.aggregate_version;
     ```
   - If version `3` is redelivered after version `5` has already been applied, the `WHERE` predicate evaluates to `false` and PostgreSQL performs a 0-row no-op.
2. **Strategy B — Atomic Event-ID Dedup Log (for Additive Counters & Balances):**
   - Version fencing cannot protect additive math (`balance = balance + 9750` or `cleared_volume = cleared_volume + 10000`), because replaying the latest version would add the amount twice.
   - Inside the same database transaction as the counter update, the consumer runs:
     ```sql
     INSERT INTO processed_events (event_id, consumer, processed_at)
     VALUES ($1, $2, NOW())
     ON CONFLICT DO NOTHING;
     ```
   - The balance or daily metric (`portal_merchant_balances`, `portal_daily_metrics`) is incremented—or decremented when a `payment.refunded` / `payment.partially_refunded` event arrives—**if and only if** the `processed_events` insert affected `1` row.

---

## Zone 5 · Transit Lifecycle, SoD Settlement, 3-Way Reconciliation, Watchdog & Lakehouse (Steps `⑪`–`⑯`)

### Steps `⑪` & `⑫` — Settlement Sweep, Segregation of Duties (Maker-Checker) & Transit Reversals
Rather than wiring money per transaction, PSPs batch merchant payouts on a settlement schedule:
1. **Multi-Node Safe Eligibility Sweep (`SettlementSweepWorker`):**
   - Scans `succeeded` payments with `settlement_batch_id IS NULL`, computes gross volume, platform fees, and reserve holds, and locks an immutable `batch.net_amount` on a new `settlement_batches` row (`state: "pending_approval"`).
   - If two nodes race on the same `(merchant_id, provider_id, currency, mode, period_start)`, the unique constraint violation is caught cleanly by `unwrap_batch_result/1` and treated as `:batch_already_open`.
2. **Database-Enforced Segregation of Duties (Maker-Checker — Proof Card C.2):**
   - High-risk financial tables enforce maker-checker separation via a PostgreSQL `CHECK` constraint:
     ```sql
     CHECK (dispatch_approved_by IS NULL OR dispatch_approved_by IS DISTINCT FROM created_by)
     ```
   - When a second operations manager approves the batch (`Settlement.approve_batch_dispatch/2`), the ledger atomically posts `batch_approved` (`Debit merchant_payable`, `Credit settlement_approved` using `batch.net_amount`) and enqueues `BankDispatchWorker`.
3. **Wire Dispatch vs. Compensating Transit Reversal:**
   - **On Bank Wire Confirmation:** `BankDispatchWorker` posts `batch_dispatched` (`Debit settlement_approved`, `Credit settlement_pending`), returning the `settlement_approved` transit account to `0`.
   - **On Rejection or Exhausted Retries:** If an approved batch is rejected (`Settlement.reject_batch_dispatch/3`) or `BankDispatchWorker` exhausts all retry attempts (`escalate_dispatch_failure/2`), the system atomically posts `batch_reversed` (`Debit settlement_approved`, `Credit merchant_payable` with `reverses_entry_id` pointing to `batch_approved`) and sets `settlement_batch_id = nil` on all payments in the batch so they are automatically swept into the next settlement cycle.
   - **Dual-Control Refund Timing:** Similarly, when a large refund requires maker-checker approval (`state: "pending_approval"`), `Disputes.create_refund/2` does **not** prematurely mutate `payment.state`, increment `refunded_amount`, or post ledger reversals; all financial mutations wait until the checker invokes `Disputes.approve_refund/3`.

### Step `⑬` — 3-Way Reconciliation & Break Resolution Engine
Internal ledger consistency is necessary but not sufficient—what if an external MNO or bank settlement file disagrees with our database?
- `Reconciliation` ingests external MNO CSV settlement reports and bank statement lines, matching them against internal payments and settlement batches (`expected_net` vs. `reported_net`).
- When `variance == 0`, the settlement transitions to `matched` / `reconciled`.
- When `variance != 0` (missing transaction, fee discrepancy, or amount mismatch), the engine opens a `reconciliation_break` with severity and SLA tracking.
- Operations analysts investigate breaks in the Portal and propose adjustments. Once approved by a second manager (Maker-Checker), Core posts a compensating `reconciliation_correction` entry against `reconciliation_suspense`—preserving an immutable audit trail.

### Step `⑭` — The 15-Minute Ledger Invariant & Transit Watchdog (`LedgerIntegrityWorker`)
Inspired by Stripe's continuous ledger reconcilers, `LedgerIntegrityWorker` runs every 15 minutes (`*/15 * * * *`) and executes `Ledger.verify_integrity/1`—four database-wide SQL proofs:
1. **Unbalanced Entries Check:** Verifies `SUM(debits) == SUM(credits)` for every `entry_id` in `ledger_postings`.
2. **Materialized Cache Drift Check:** Verifies that every `ledger_balances.balance` equals the live `SUM(CASE WHEN direction = 'debit' THEN amount ELSE -amount END)` from `ledger_postings`.
3. **Non-Negative Liability & Transit Check:** Verifies that no account with `allows_negative = false` (`merchant_payable`, `merchant_reserve`, `escrow_held`, `payout_transit`, `settlement_approved`) has crossed into a net-debit (`balance > 0`) position.
4. **Stuck Transit Account Check (The "Back-to-Zero" Rule):** Identifies any `payout_transit` or `settlement_approved` account whose balance remains non-zero past the staleness cutoff (`stuck_transit_minutes`) and emits a structured error log with full account diagnostics for Alertmanager.

### Step `⑮` — Medallion Data Lakehouse (`Bronze → Silver → Gold`) & Closed-Loop ML
To keep heavy analytical queries, regulatory reporting, and ML feature engineering completely off the transactional OLTP database (`core_db`), domain events flow into an S3 + DuckDB lakehouse (`yagye_data`):
1. **Bronze Layer (Immutable Raw NDJSON):** `DataLakeIngestionWorker` polls `outbox_messages` every 60 seconds, validates each event envelope against a 9-family `SchemaRegistry`, and writes Hive-partitioned NDJSON (`events/dt=YYYY-MM-DD/*.ndjson`) to S3. Any envelope that fails schema validation is written to `events/rejected/dt=YYYY-MM-DD/` rather than dropped.
2. **Silver Layer (Deduplicated, PII-Hashed Parquet):** Hourly DuckDB jobs deduplicate on `event_id`, cast types, SHA-256 hash PII fields, and write columnar Parquet partitioned by `effective_date`. Automated `SilverQuality` assertions log warnings to Loki if `dropped_rows > 0` or `null_amount_count > 0`.
3. **Gold Layer & Closed-Loop ONNX Model Training:** Aggregated Gold tables (`provider_health_hourly`, `merchant_features_weekly`) feed Bank of Ghana regulatory reports and train XGBoost/LightGBM models exported to **ONNX** with a `champion.flag` in S3. `yagye_scoring` loads those ONNX models to power real-time routing and fraud scoring in Step `⑥`—closing the loop between historical data and live transaction decisions.

### Step `⑯` — Unified Structured JSON Logging, W3C Trace Propagation & Tail-Sampled Observability
Every service in the monorepo (`yagye_core`, `yagye_portal`, `yagye_checkout`, `yagye_simulator`, `yagye_scoring`, `yagye_data`) emits an identical structured JSON log schema:
- **Top-level fields:** `time`, `severity`, `message`, `trace` (32-hex W3C trace ID), `span` (16-hex span ID), and `metadata`.
- **Nested `metadata`:** `service`, `environment`, `release`, `host`, `request_id`, `method`, `path`, `status`, `duration_ms`, `controller`, `action`, `merchant_code`, `mode`.
- **Async W3C `traceparent` Propagation:** When a request enters the Portal or Core API and schedules an Oban background job (`PaymentDispatchWorker`, `RefundDispatchWorker`), the active OpenTelemetry `traceparent` is serialized into the job arguments, restored when the worker executes, and forwarded in outbound `PspHttp` headers to `yagye_simulator` (and back in the simulator's webhook callback).
- **Tail-Based Sampling & Strict PII Redaction:** Grafana Alloy buffers trace spans for a 10-second decision window—retaining **100% of traces containing any error span** and **100% of slow traces (`>1000ms`)** while sampling routine healthy traffic—and strips sensitive SQL statements (`users`, `merchants`, `kyb_documents`) so no MSISDN, card PAN, email, or secret key ever enters Tempo, Loki, or Prometheus.
