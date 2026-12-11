# Yagye System Architecture: Justification and Design Decisions

**Last updated:** 2026-12-09

This document explains *why* Yagye is built the way it is — not as a list of technologies,
but as a progression of problems encountered and the reasoning behind each solution. Every
section follows the same pattern: the challenge, why the obvious approaches fail, what was
chosen, the edge cases that forced further refinement, and a concrete example from the system.

For the async messaging layer specifically (Oban, the transactional outbox, Redpanda, RabbitMQ,
and the idempotency state machine), see `docs/architecture/messaging-architecture.md`. That
document covers those five components in depth. This document addresses all other architectural
domains and completes the picture.

---

## Table of Contents

1. [Financial Integrity Layer](#1-financial-integrity-layer)
2. [Identity and Reference Layer](#2-identity-and-reference-layer)
3. [API Contract Layer](#3-api-contract-layer)
4. [Mode Isolation Architecture](#4-mode-isolation-architecture)
5. [Bounded Context Architecture](#5-bounded-context-architecture)
6. [Payment Routing Engine](#6-payment-routing-engine)
7. [Settlement and Reconciliation](#7-settlement-and-reconciliation)
8. [Portal as Read Model](#8-portal-as-read-model)
9. [Security, Access Control, and Audit Trails](#9-security-access-control-and-audit-trails)
10. [Observability](#10-observability)
11. [Circuit Breakers and Provider Resilience](#11-circuit-breakers-and-provider-resilience)
12. [Rate Limiting](#12-rate-limiting)
13. [Webhook Delivery Reliability](#13-webhook-delivery-reliability)

---

## 1. Financial Integrity Layer

### The core challenge

A payment service provider moves real money. The question is not "how do we store amounts?"
but rather: "if a bug corrupts our data at 2 AM, can we reconstruct exactly where every minor
unit was, prove it to a regulator, and demonstrate that no money was created or destroyed in
the process?"

This question rules out the simplest approaches immediately.

### Why a running balance is insufficient

The obvious design stores a `balance` column per account. When a payment succeeds, increment
the merchant's balance. When a fee is charged, decrement it. Fast to read, simple to write.

The problem is that a balance is a snapshot. If a race condition, a bug in a migration,
or a hardware fault corrupts the number, you have no history from which to reconstruct the
correct value. The history is gone — you only know what the number says now. This fails the
audit trail requirement. It also fails under concurrent writes: two simultaneous fee deductions
both read the same balance, both subtract their amounts, and the last write wins. One deduction
silently disappears.

Regulated payment institutions have faced enforcement action specifically because of running
balance corruption. This is not a theoretical concern.

### The double-entry ledger

Double-entry bookkeeping records every money movement as two entries — one debit and one
credit of equal magnitude. The sum of all debits always equals the sum of all credits across
the entire ledger. This invariant, called sum-zero, makes the ledger self-auditing: any
discrepancy is immediately detectable by a SQL aggregation, and any balance can be recomputed
from scratch by replaying the posting rows.

Yagye's ledger has four tables:

```
ledger_accounts   — the named pots (settlement_pending, merchant_payable, etc.)
ledger_entries    — a header record per financial event
ledger_postings   — the debit/credit rows, two or more per entry
ledger_balances   — a materialised cache (not the source of truth)
```

When a customer pays GHS 100 and Yagye's fee is GHS 2.80:

```
Entry 1: payment_received
  DEBIT   settlement_pending   10000 pesewas
  CREDIT  merchant_payable     10000 pesewas

Entry 2: fee_charged
  DEBIT   merchant_payable       280 pesewas
  CREDIT  processing_revenue     280 pesewas

Sum check: DEBITS (10000 + 280) = CREDITS (10000 + 280) ✓
Net merchant_payable: 10000 − 280 = 9720 pesewas (GHS 97.20)
```

The database enforces this invariant with a deferred constraint trigger that fires at COMMIT
time, after both sides of an entry have been inserted:

```sql
CREATE CONSTRAINT TRIGGER assert_sum_zero
  AFTER INSERT ON ledger_postings
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION check_entry_sum_zero();
```

It is structurally impossible to commit an unbalanced entry. Even a developer running raw SQL
in a psql session cannot accidentally corrupt the ledger without triggering this exception.

The application role is also explicitly denied UPDATE and DELETE on `ledger_postings`. Corrections
are made through compensating entries — a new posting pair that inverts the original — leaving
the original incorrect postings in the audit trail as evidence of what happened and when.

### The performance edge case: summing postings is slow

There is a well-known cost with pure double-entry ledgers. Computing a merchant's current
balance requires:

```sql
SELECT SUM(CASE WHEN direction = 'credit' THEN amount ELSE -amount END)
FROM ledger_postings
WHERE account_id = $1;
```

For a merchant who has been active for two years, this scans millions of rows on every balance
read. In a dashboard that shows balances to a hundred merchants simultaneously, this becomes
a bottleneck.

The naive fix — storing a running balance alongside the ledger — reintroduces the race
condition the ledger was chosen to avoid.

### The resolution: ledger_balances with a bigserial watermark

`ledger_balances` holds a materialised running balance for each account, updated atomically
inside the same `Ecto.Multi` transaction as the posting insert:

```sql
INSERT INTO ledger_balances (account_id, balance, last_posting_id)
VALUES ($account_id, $delta, $posting_id)
ON CONFLICT (account_id) DO UPDATE
  SET balance        = ledger_balances.balance + EXCLUDED.balance,
      last_posting_id = EXCLUDED.last_posting_id;
```

The `last_posting_id` column is the critical addition. It is a watermark: the balance value
is provably correct for all postings with `id <= last_posting_id`. Because it updates inside
the same transaction as the posting insert, the cache can never be ahead of or behind the
truth — if the transaction rolls back, so does the cache update.

This is why `ledger_postings.id` is a `bigserial` rather than a UUID like every other entity:

1. Dense integers enable meaningful watermarking. A UUID watermark would need a separate
   timestamp column with millisecond granularity — insufficient when two postings land in
   the same millisecond. The bigserial provides total ordering within the database.
2. Posting IDs are never exposed in API responses or webhook payloads, so the
   readability argument for prefixed UUIDs does not apply here.
3. Sequential integer inserts into a B-tree index cause no page splits, reducing index
   fragmentation on the highest-write table in the system.

Balance reads are now O(1): a single primary-key lookup on `ledger_balances`. The full
`SUM()` scan over postings is performed only by the `LedgerIntegrityWorker`, which runs
every 15 minutes as a background integrity check — explicitly not on the hot path.

### Bitemporal timestamps

Each ledger entry carries two timestamps:

- `effective_at` — when the payment occurred, as the merchant sees it (business date)
- `recorded_at` — when the database row was inserted (system date)

For normal operations these are identical. For a backdated correction — a provider confirms
a payment that occurred yesterday — `effective_at` is yesterday and `recorded_at` is now.
This allows correct reporting across any date range without special-casing corrections.

### Integer minor units

All monetary amounts are stored as `bigint` in the smallest currency unit — pesewas for GHS,
cents for USD, pence for GBP. `GHS 100.00` is stored as `10000`.

The reason is IEEE 754 floating-point arithmetic. `0.1 + 0.2` in a 64-bit float produces
`0.30000000000000004` — not a rounding curiosity but mathematically correct binary arithmetic.
Summing one thousand small amounts in different orders produces different results. Distributing
a total across three parties produces remainders that have no exact binary representation.

The `Decimal` library avoids IEEE 754 but adds a dependency and requires all arithmetic to
go through explicit function calls. The integer approach uses native CPU integer arithmetic,
which is exact, primitive, and requires no external library.

When distributing a total across multiple parties — splitting GHS 100 three ways — the
largest-remainder algorithm ensures every minor unit is accounted for:

```
Floor division: 3333 | 3333 | 3333 = 9999 (1 pesewa short)
Largest remainder wins the deficit: 3334 | 3333 | 3333 = 10000 ✓
```

The ledger's sum-zero invariant will reject any distribution that does not add up — so the
allocation algorithm is not merely a best practice, it is enforced at commit time.

---

## 2. Identity and Reference Layer

### The challenge

Records need stable public identifiers. The identifier appears in API responses, webhook
payloads, URLs, log lines, and support tickets. The wrong choice for identifiers creates
three distinct problems:

1. Sequential integers are enumerable. A merchant testing `GET /v1/payments/1`, `/2`, `/3`
   can scrape another merchant's data if access control has any gap.
2. Standard UUIDs (v4) are opaque. A log line with a bare UUID tells you nothing about
   which kind of record it refers to. Finding the record requires a database query.
3. Random UUIDs (v4) insert into a B-tree index at unpredictable positions, causing page
   splits and index fragmentation on high-write tables.

### Prefixed UUIDv7

UUIDv7 (RFC 9562) encodes a Unix millisecond timestamp in the first 48 bits, followed by
74 bits of randomness. This gives:

- **Lexicographic sort = chronological order.** Records sorted by their ID are sorted by
  creation time. This is the foundation of the cursor-based pagination strategy (§3).
- **B-tree friendliness.** New IDs are always larger than old ones, so inserts always go
  to the rightmost leaf of the index. No page splits.
- **Collision safety.** 74 bits of randomness: brute-force enumeration is infeasible.

Every entity type gets a two-to-four character prefix: `pay_` for Payment, `mch_` for
Merchant, `sbt_` for SettlementBatch. The prefix is applied at generation time and stored
in the database as plain text. Looking at any bare ID in a log, a Slack alert, or a support
ticket immediately tells you what kind of record it is.

This design is safe to expose publicly. It is not guessable (74 bits of randomness), not
enumerable (uniform random component), and self-describing.

### The on-conflict detection gotcha

There is a subtle failure mode when using UUIDv7 with `ON CONFLICT DO NOTHING` — specifically
in the idempotency key table. Because the library (`Uniq.UUID`) pre-generates the ID before
the INSERT, a conflicting insert returns `{:ok, struct}` with the pre-generated ID, not the
conflicting row's existing ID. The `:ok` return cannot be used to infer whether the insert
was a no-op.

The correct pattern is always to fetch from the database after an ON CONFLICT insert:

```elixir
{:ok, _} = Repo.insert(changeset, on_conflict: :nothing)
key = Repo.get_by(IdempotencyKey, merchant_id: mid, key: k)
# key.state tells you whether this is a replay or a new claim
```

This is documented explicitly because the naive pattern — trusting the `:ok` return —
silently misses conflicts for UUID-primary-key tables. It is a bug that only surfaces under
concurrent load.

---

## 3. API Contract Layer

### The challenge

Developer experience in a PSP API is not cosmetic — it is a retention and onboarding metric.
Merchants integrate once and rarely change. If the first integration experience is confusing,
inconsistent, or opaque about errors, the merchant goes to Paystack or Flutterwave. Consistency
matters more than cleverness.

Three specific problems needed solving:

1. Error responses from different endpoints had different shapes depending on what generated
   the error. Phoenix validation errors, Ecto changeset errors, and authentication failures
   each produced their own JSON structure.
2. List endpoints with offset pagination become unusable on large datasets and produce
   incorrect results during concurrent inserts.
3. Test keys could potentially reach live endpoints, with real financial consequences.

### A single error envelope

Every error from `/v1/*` uses the same structure:

```json
{
  "error": {
    "type": "invalid_request_error",
    "code": "amount_too_small",
    "message": "The minimum charge amount is GHS 1.00 (100 pesewas).",
    "param": "amount"
  }
}
```

`type` is the broad category (client fault vs server fault). `code` is the machine-readable
constant that client code branches on. `message` is for the developer, not the end user.
`param` names the offending field for validation errors.

Stripe's envelope was adopted directly because it has been refined over fifteen years and
carries an existing mental model for every developer who has integrated with a payment API.
Inventing a new taxonomy would impose a learning cost with no benefit.

The envelope is the first thing validated in every integration review. A controller that
returns a bare string on an error path, or a `{message: "..."}` without the outer `error`
key, is a contract violation caught in code review.

### Keyset pagination instead of offset

Offset pagination (`LIMIT 100 OFFSET 300`) requires PostgreSQL to scan and discard the first
300 rows before returning results. At page 1000, it scans 100,000 rows to return 100.
Cost grows linearly with page depth, not logarithmically. For a merchant with 2 million
payments requesting the five-hundredth page, the query time can exceed 10 seconds.

There is also a correctness problem: the dataset is live. If a new payment arrives between
the client's first and second page request, every row in subsequent pages shifts by one
position. A reconciliation script iterating all payments will silently skip one record or
double-count another.

Cursor-based pagination anchors to the last-seen record's ID:

```sql
SELECT * FROM payments
WHERE merchant_id = $1 AND id > $cursor
ORDER BY id ASC
LIMIT 101;
```

Cost is O(log N) — the B-tree index seeks directly to the cursor position, regardless of
how many records precede it. Newly inserted records do not affect pages already fetched.
Fetching one extra row (101 instead of 100) lets us determine `has_more` without a COUNT(*)
query, which would require a full sequential scan on a live table.

UUIDv7 makes this work: because the ID encodes a millisecond timestamp, lexicographic string
comparison on `id` is equivalent to chronological comparison. No separate `created_at` index
is needed for the cursor.

### Mode-aware API keys

Every API key is bound to a mode: `simulation`, `sandbox`, or `live`. The key's prefix
encodes the mode visually (`ysk_live_...`, `ysk_test_...`), and the `VerifyMode` plug
enforces it structurally: a simulation-mode key cannot issue live-mode requests, and a
live-mode key cannot reach simulation endpoints.

This separation is structural, not procedural. It is impossible to accidentally hit live
endpoints with test keys because the key itself cannot authenticate against live resources —
not because a developer remembered to check the environment variable.

The raw key is returned exactly once, at creation time. It is never stored in Yagye's
database (only a SHA-256 hash is stored). Lost keys cannot be retrieved — they must be
revoked and reissued. This matches Stripe's model, which has become the industry standard
for a reason: logging a secret key is a common security incident, and one-time display
eliminates the possibility of key exposure through logs, database backups, or screenshots.

---

## 4. Mode Isolation Architecture

### The challenge

Yagye serves three operational modes simultaneously: simulation (developer-safe, against
Yagye's own simulator), sandbox (testing against real provider sandboxes), and live (real
money). Keeping these completely separate is not just about developer convenience — mixing
modes has caused real financial incidents at other payment providers. Test traffic hitting
live rails can charge real customers.

### The simulator as a permanent fixture

Real provider sandboxes have three problems: they go down (breaking CI), they cannot be
instructed to produce a timeout 4% of the time (no deterministic failure testing), and they
use their own vocabulary (`AUTHORISED` from one provider, `APPROVED` from another) that
leaks into the domain model if not carefully contained.

Yagye's gateway simulator (`yagye_simulator`) is a real Phoenix application with its own
PostgreSQL database. It speaks the same HTTP wire protocol as real providers. It is not a
mock — it is a model of the contract. The `ProviderAdapter` behaviour defines five functions
(`charge`, `void`, `refund`, `verify_webhook`, `parse_webhook`). The simulator implements
the same behaviour, as will every real provider adapter.

The deliberate vocabulary mismatch is enforced: the simulator uses `charge_ref` not
`payment_id`, `PENDING_AUTH` not `requires_action`, `WALLET` not `mobile_money`. If any
simulator-specific word appears inside `YagyeCore.Payments`, the Anti-Corruption Layer has
failed. This is enforced at compile time by the `Boundary` library.

### The simulation dispatch problem: code vs adapter_module

There is a subtle tension in simulation mode. The routing layer resolves a real provider
struct for each payment — `mtn_momo_gh`, `telecel_cash_gh`, and so on — because the
`provider_code` appears in every outbox event and is used for ML training data, settlement
batching by provider, and analytics.

If simulation dispatch were implemented by overriding `provider.code` to `"simulator"`,
all outbox events would report `provider_code: "simulator"` regardless of which network was
actually involved. The ML model training on those events could not distinguish MTN from
Telecel — they would all appear as one unlabelled provider. Training labels corrupted during
simulation mode delay a working routing model by weeks.

The correct solution overrides only `adapter_module` — the field that controls which Elixir
module handles the HTTP call — while leaving `provider.code` intact:

```elixir
sim_adapter = "YagyeCore.Payments.Adapters.SimulatorAdapter"
{:ok, {%{provider | adapter_module: sim_adapter}, credential_map, %{source: :static}}}
```

The dispatch goes to the simulator. The outbox event carries the real network code. Data
quality is preserved from day one.

### The consumer ACL: Core events into Portal language

A second Anti-Corruption Layer operates in the reverse direction: protecting the Portal
(Rails application) from Core's internal vocabulary. Core uses state-machine terminology
(`"succeeded"`, `"chargebacked"`), Elixir conventions (`inserted_at`), and internal naming
(`public_id`, `method`). If the Portal's Karafka consumers read these field names directly,
every Core rename breaks Portal silently — no compile error, no test failure, until the
next event arrives in production and the wrong field is nil.

A plain Ruby class (no ActiveRecord dependency) translates inbound Core event payloads
before any projection logic touches them:

| Core field/value | Portal ACL output | Reason |
|---|---|---|
| `state: "succeeded"` | `status: "paid"` | Core records a state-machine fact; Portal shows a customer label |
| `state: "chargebacked"` | `status: "refunded"` | Two Core states collapse to one Portal display state |
| `method: "card"` | `payment_method: "card"` | Avoids collision with Ruby's `Object#method` |
| `mode: "sandbox"` or `"simulation"` | `mode: "test"` | Portal normalises two non-live modes into one |
| `inserted_at` | `created_at` | Each framework uses its convention; translation happens here |

One file changes when Core renames a field. All consumers are unaffected. The ACL is the
single most critical class to unit-test in the projection pipeline — it has no database
dependency and runs hundreds of tests in milliseconds.

---

## 5. Bounded Context Architecture

### The challenge

How should a team of three to eight engineers organise a codebase that handles payments,
ledger accounting, merchant management, routing, settlement, and webhooks — without creating
a tangled ball of dependencies or prematurely splitting into microservices?

### Why microservices now would be counterproductive

A microservices split at Yagye's current scale would require:

- Network latency and timeout handling on every cross-service call that is currently an
  in-process function call
- Distributed transaction coordination (two-phase commit, or saga choreography) for
  operations that currently commit atomically in one PostgreSQL transaction
- Separate CI pipelines, deployment cadences, and health checks
- Service discovery and circuit breakers for internal communication

The BEAM (Erlang VM) already provides in-process concurrency with per-process fault
isolation. An Oban job that crashes does not take down the HTTP handler. A Broadway consumer
that panics is restarted by its supervisor without affecting payment dispatch.

The correct expansion path: carve out a service when a bounded context has a measurably
different scale or deployment requirement — not before.

### Why Phoenix umbrella apps were also rejected

Phoenix umbrella apps compile together and share a build graph. They are not separate
services; they provide a false sense of isolation. The build-time coupling means a change
in one app can break compilation in another, while the runtime coupling means they must
deploy together anyway.

### DDD-lite: the structure chosen

Yagye uses Domain-Driven Design principles without a full event-sourcing framework:

- **Bounded contexts** — each domain (Payments, Merchants, Ledger, Routing, Settlement)
  is a separate Elixir context module with an explicit public API. No context calls another
  context's private functions or schemas.
- **Domain events** — state changes produce events written to the outbox. Events are facts
  about the past, not commands to be executed.
- **Aggregates** — each Payment, Merchant, and SettlementBatch is a root aggregate whose
  current state is authoritative in one PostgreSQL row.

Every domain context follows the same folder structure:

```
lib/yagye_core/
  payments/
    payments.ex          ← public API
    schemas/
      payment.ex
    commands/
      create_payment.ex
    events/
      payment_succeeded.ex
    workers/
      payment_dispatch_worker.ex
```

Module names mirror file paths. `YagyeCore.Payments.Schemas.Payment` lives in
`lib/yagye_core/payments/schemas/payment.ex`. Deviating from this convention breaks
`mix xref` caller/callee analysis and makes `Boundary` declarations unmaintainable.

### Why no event sourcing (Commanded)

Event sourcing — storing state as an immutable stream of events and deriving current state
by replaying them — is expressive and provides a complete audit trail by construction.
It was explicitly evaluated and deferred.

The costs at this stage: snapshotting for large aggregates, event schema migrations when
payloads change, replay time growing with event volume, and a significantly steeper
onboarding curve for new engineers.

The outbox already publishes events — the system is event-driven even without event sourcing.
The current state is authoritative in a PostgreSQL row, with the full event stream available
in the outbox for replay. Switching to full event sourcing later is tractable once the
concrete need (time-travel queries, complete temporal audit at the aggregate level) materialises.

### The two-layer rule

`YagyeCoreWeb` may call `YagyeCore`. `YagyeCore` must never call `YagyeCoreWeb`. Controllers
are thin: parse params, call one context function, render the result. No business logic lives
in a controller. No context function knows what an HTTP status code is.

This is enforced at compile time by the `Boundary` library. Any module that crosses the
boundary without an explicit export declaration causes a compiler warning. The rule makes
the entire domain layer testable without starting the HTTP server.

---

## 6. Payment Routing Engine

### The challenge

A payment in Ghana involves at least three mobile money networks (MTN, Telecel, AirtelTigo)
and eventually card acquirers. The routing engine must select the correct provider for each
payment. But the choice is not always free.

### The MoMo constraint

For mobile money, the customer's MSISDN determines the network with no ambiguity. An MTN
MSISDN can only be charged via MTN MoMo — there is no cross-network interoperability on
MoMo rails. A routing decision that attempts to send an MTN number through Vodafone's
gateway will fail at the provider level, not at the routing level, wasting a transaction
attempt and introducing a delay.

Provider selection for MoMo is therefore MSISDN-deterministic. The routing engine does not
"choose" a provider for MoMo; it validates that an active rule exists for the detected
network and returns the correct provider. For card payments, the routing decision involves
multiple eligible providers and actual selection logic.

### The dual-scope requirement

Yagye operates under two business models simultaneously. In Model A (the PSP), Yagye's
ops team decides routing for all merchants — merchants have no visibility into this. In
Model B (orchestration, enterprise merchants), merchants bring their own provider
relationships and control their own routing via a visual rule builder.

Both models must share the same routing infrastructure. Building Model B on top of a
Model A-only schema would require a breaking migration when enterprise merchants are
onboarded.

A single `routing_rules` table with a `scope` discriminator (`platform` | `merchant`)
allows both to coexist. Evaluation is two-phase: merchant-scope rules are evaluated first
(ordered by priority); if none match, platform-scope rules are the fallback.

### The NULLS DISTINCT problem

A naive composite unique index on `(scope, merchant_id, mode, priority)` does not enforce
platform-scope uniqueness. In SQL, `NULL != NULL`, so two rows with the same `(mode, priority)`
and `merchant_id = NULL` do not conflict against each other. Two platform rules could share
the same priority slot.

The solution is two partial unique indexes — one per scope — which sidestep NULL semantics
entirely:

```sql
-- No two platform rules may share (mode, priority)
CREATE UNIQUE INDEX routing_rules_platform_mode_priority_index
  ON routing_rules (mode, priority)
  WHERE merchant_id IS NULL AND scope = 'platform';

-- No two rules for the same merchant may share (mode, priority)
CREATE UNIQUE INDEX routing_rules_merchant_mode_priority_index
  ON routing_rules (merchant_id, mode, priority)
  WHERE merchant_id IS NOT NULL AND scope = 'merchant';
```

This is documented in the migration comment because developers who do not know the
PostgreSQL NULL behaviour in unique indexes will not understand why there are two indexes
instead of one.

### The visual routing builder and the MoMo node constraint

Enterprise merchants configure routing via Drawflow, a visual node-graph editor. The node
vocabulary includes a `SplitNode` (percentage traffic split between two providers) and a
`FallbackNode` (retry with same-method provider on failure). Both nodes explicitly carry
the annotation "cards and bank only — not between mobile networks."

This constraint exists in the UI because a merchant who builds a graph that splits MTN
MoMo traffic between two providers will find that half their payments fail — the alternate
provider cannot charge an MTN number. The UI surfaces the constraint at graph-build time,
before the merchant publishes the configuration to Core.

Every `payment_attempts` row stores the `routing_configuration_id` that was active when
it was dispatched. This creates an immutable audit trail: changing routing rules after the
fact does not alter historical records. Post-incident analysis can answer "was this payment
affected by the routing change on date X?" without time-traveling through configuration history.

---

## 7. Settlement and Reconciliation

### The challenge

Settlement is the process of moving accumulated merchant payables from Yagye's ledger into
the merchant's bank account. It has a chain of responsibilities: compute the net amount,
get it approved, dispatch the bank wire, and verify that what arrived matches what was sent.
Any break in this chain either delays the merchant receiving their funds or creates a
financial discrepancy that must be explained to the central bank.

**Terminology note.** There are two distinct flows, and the portal labels them differently
from the internal domain names:

- **Settlement** (Core domain name: `settlement_batch`) — Yagye pays the merchant.
  Yagye's ops team aggregates all `succeeded` payments into a batch, obtains maker-checker
  approval, and dispatches a bank wire to the merchant's registered bank account. In the
  **portal UI**, this is surfaced to merchants under the label **"Payouts"** — money the
  merchant receives from Yagye for collected transactions. The portal model is
  `PortalSettlement` (table `portal_settlements`), and what merchants see as "Settlement
  ref" on the detail page is the internal `settlement_code`. Merchants also read these via
  `GET /v1/settlements` with the `settlements:read` scope. This section describes this flow.

- **Payout Request** (Core domain name: `payout`) — A merchant requesting an early or
  ad-hoc release of their own unsettled balance before the normal settlement cycle runs.
  The merchant's finance user submits a request via the portal ("Payout Requests" section);
  an ops user from Yagye reviews and approves it (SoD enforced — the approver cannot be
  the same person who submitted); on approval, `CoreApiClient.create_internal_payout` is
  called and `PayoutSagaWorker` sends the funds to the merchant's verified payout
  destination (their own bank account or mobile money, registered in Settings → Payouts).
  This is **not** a marketplace disbursement feature — the merchant is requesting their own
  money, not sending money to third parties. A marketplace payout API (`POST /v1/payouts`)
  exists in Core but has no merchant self-service portal UI yet.

### Locking the net amount

Settlement batch amounts could theoretically be computed at dispatch time, using the latest
fee rules applied to the period's transactions. This creates a race condition: if fee rules
change between batch creation and bank wire dispatch, the amount in the wire differs from
what the batch record says.

`settlement_batches.net_amount` is computed once, at batch creation time, and is thereafter
immutable. The `BankDispatchWorker` reads this locked amount for the wire transfer. The batch
record and the wire amount are always identical.

### Segregation of Duties at the database level

Settlement approval enforces a four-eyes principle: the person who creates the batch cannot
approve it. This is not enforced by the portal UI alone — it is enforced by a database
CHECK constraint:

```sql
CHECK (
  dispatch_approved_by IS NULL
  OR dispatch_approved_by IS DISTINCT FROM created_by
)
```

A developer running raw SQL cannot insert an auto-approved batch without disabling this
constraint. The constraint fires in Core's PostgreSQL, where the write actually occurs —
not in Portal's read-model database, which could not enforce it anyway.

The same maker-checker pattern applies to manual ledger adjustments (`adjustment_approvals`)
and to pricing plan activation (`pricing_plans.activated_by IS DISTINCT FROM created_by`).

### Reconciliation for indeterminate outcomes

MTN MoMo periodically sends USSD prompts that the customer approves, but then fails to
call back Yagye's webhook. The charge was applied but Yagye does not know. The payment
attempt enters `resolution_pending` state.

Reconciliation is the process that closes this loop. Each `payment_attempts` row stores an
`idempotency_token` — a UUID that Core generated and sent to MTN as `X-Reference-Id` in
the original charge request. During reconciliation sweeps, Core queries MTN with this token:

```
ReconciliationWorker:
  A. MTN: SUCCESSFUL → write ledger entries, mark payment succeeded (late booking)
  B. MTN: FAILED     → mark failed, tell merchant
  C. MTN: 404        → charge never applied, mark timed_out
  D. MTN: 503        → reschedule with exponential backoff
  E. No response after 7 days → mark abandoned, raise ops alert
```

Without the idempotency token, a post-timeout query to MTN would be impossible — amount
plus MSISDN alone are not unique enough to identify a specific transaction. The token is
the mechanism that makes reconciliation tractable.

### The LedgerIntegrityWorker watchdog

A cron job (`LedgerIntegrityWorker`) runs every 15 minutes and asserts four invariants
across the entire ledger:

1. No entry has an unbalanced debit/credit sum.
2. No `ledger_balances` row has drifted from the full `SUM()` of its postings.
3. No account that should not go negative (merchant payable, merchant reserve, escrow held)
   has a net-debit balance.
4. No transit account (`settlement_approved`, `payout_transit`) has remained non-zero past
   the staleness cutoff without being cleared by a completion or compensating reversal.

The fourth invariant is the settlement watchdog. A `settlement_approved` account should be
zero within hours: once the batch is approved, the bank wire should clear it. If it stays
non-zero for days, something in the dispatch chain has stalled. The watchdog surfaces this
before it becomes a merchant complaint.

---

## 8. Portal as Read Model

### The challenge

The Portal is a Rails application. Core is an Elixir/Phoenix application. They have separate
databases. How does Portal show a merchant their payment history, available balance, and
settlement status — data that Core owns — without direct database access?

### Why Portal cannot query Core's database directly

The simplest solution is a cross-database join or a read replica that Portal queries. This
is explicitly not done, for three reasons:

1. **Security boundary.** Portal credentials exposed in a Rails credential file would grant
   read access to Core's ledger, payment, and settlement tables. A Portal compromise would
   expose all financial data. The API boundary forces every Portal query through Core's
   authentication and authorisation layer.

2. **Schema stability.** If Portal queries Core's tables directly, every Core schema change
   is a bilateral contract — Core cannot rename a column without breaking a Portal query.
   The event-driven projection pipeline means Core's schema is Core's private concern.

3. **Read optimisation.** Core's write model is normalised for correctness under concurrent
   writes. Portal's read queries need denormalised, pre-joined projections optimised for
   the specific UI views. These are different shapes.

### What Portal is authoritative for

```
✓ User sessions and authentication (Devise + TOTP)
✓ RBAC roles, permissions, role assignments
✓ Portal notifications and alerts
✓ Merchant branding settings
✓ Webhook endpoint configuration
✓ API key metadata (the hash lives in Core; the label and status are Portal's)
✓ Saved filters and UI preferences
✓ Portal audit log (logins, exports, role changes)
```

Everything financial — ledger balances, payment state, settlement amounts, fee calculations,
dispute results — is authoritative in Core. Portal projections of this data may be one to
two seconds behind Core. For authoritative reads (reconciliation exports, settlement
confirmations), Portal calls Core's internal API, not its own tables.

### The projection pipeline

```
Core DB: outbox_messages (unpublished)
         ↓
OutboxRelayWorker (every ~1 second)
         ↓
Oban: PaymentProjectionWorker  →  Portal DB: portal_payments (upsert, version-fenced)
Oban: MerchantBalanceProjection → Portal DB: proj_merchant_balances (event-id deduped)
         ↓
Solid Cable broadcast → Turbo Stream → browser live update
```

At P14 the Oban relay is replaced by Redpanda and the projection workers become Karafka
consumers. The idempotency strategies — version fencing for state projections, event-id
deduplication for counter projections — remain unchanged. The projection logic is
broker-agnostic.

### "Rebuilt, not versioned"

Portal projection tables do not use soft deletes or versioning. If a projection row is
corrupted or incorrect, it is rebuilt by replaying the Core events from the outbox. Soft-
deleting a row that will be rebuilt anyway adds overhead without benefit.

This is the opposite of Core's policy, where records must never be deleted. The distinction
is source-of-truth vs projection. Core rows are evidence; Portal rows are views derived
from that evidence.

---

## 9. Security, Access Control, and Audit Trails

### The challenge

A PSP portal serves multiple audiences: merchant finance teams, merchant developers, merchant
support agents, Yagye ops analysts, Yagye ops managers, and compliance officers. Each
audience needs access to different functions, and some functions must be performed by one
person and approved by a different one. Access controls must be enforceable without a code
deployment, and must be provable to a regulator.

### Dynamic database-backed RBAC

Hardcoding permission checks in application code (`if role == "ops_manager"`) creates three
problems: adding a permission requires a code deployment, auditing what a role can do requires
reading code, and creating a custom role requires code changes.

Yagye's RBAC stores roles, permissions, and their relationships as database rows. Eight
system roles are seeded at P13 and cannot be deleted via the portal UI:

| Role | Scope | Capability |
|---|---|---|
| merchant_owner | merchant | Full merchant control |
| merchant_finance | merchant | Payments, settlements, exports |
| merchant_developer | merchant | API keys, webhooks, integration |
| merchant_support | merchant | Payments read-only |
| ops_analyst | internal | Ops read-only across all merchants |
| ops_manager | internal | Ops write (KYB, routing decisions) |
| compliance_analyst | internal | Compliance reads |
| compliance_manager | internal | Compliance decisions |

The `permitted?` check in every Pundit policy queries the join of `user_roles →
role_permissions → permissions`. The result is populated once per request into a
request-scoped `Current.permissions` set, so the first check costs one SQL query and
subsequent checks are O(1) set lookups.

### Two-track access control

Not all access goes through the permission grant matrix. Actions that should be impossible
for any merchant role — dispute resolution, KYB approval, bank statement access — are gated
directly on `user.internal_staff?`, with no permission row needed:

```ruby
def approve_kyb? = user.internal_staff?   # no merchant can ever do this
def view_payments? = permitted?("payments.view")  # both merchant and ops can
```

This keeps the grant matrix auditable without a wildcard `can :manage, :all` for ops.
Adding a new ops-exclusive feature is two lines of code and no seed file change.

### Time-boxed elevation

`user_roles.expires_at` allows temporary elevation for incident response:

```ruby
UserRole.create!(
  user_id: ops_user.id,
  role_key: "ops_manager",
  expires_at: 4.hours.from_now,
  granted_by_id: granting_admin.id
)
```

After four hours, `permitted?` returns false — the expiry is enforced at query time, not
by a cron job. The expired role remains in the table as an audit trail: who had what
access, for how long, granted by whom.

Scope enforcement is also at the DB level: an ops user cannot be assigned a merchant-scope
role, enforced by a CHECK constraint. A buggy Rails callback cannot violate it.

### Segregation of Duties via CHECK constraints

Maker-checker rules across the system are enforced at the database, not the application:

```sql
-- Settlement: approver ≠ creator
CHECK (dispatch_approved_by IS NULL OR dispatch_approved_by IS DISTINCT FROM created_by)

-- Pricing plan activation: activator ≠ creator
CHECK (activated_by IS NULL OR created_by IS DISTINCT FROM activated_by)

-- Adjustment approvals: approver ≠ proposer
CHECK (approved_by IS NULL OR approved_by != proposed_by)
```

The database is the last line of defence. Application code enforces the same rules, but
if a bug bypasses the UI checks, the database constraint catches it.

### No hard deletes and RESTRICT foreign keys

A PSP domain record — a payment, a routing rule, an invoice, a ledger entry — is part of
a financial audit trail by definition. Deleting it destroys evidence.

Regulatory frameworks require that financial records be available for audit for five to
seven years minimum. The simplest enforcement mechanism is to never physically delete domain
records. HTTP verbs map to state transitions, not deletion:

```
DELETE /v1/merchants/:id/keys/:id  →  sets api_keys.revoked_at = now()
DELETE /internal/routing-rules/:id →  sets routing_rules.active = false
```

All foreign keys use `ON DELETE RESTRICT`. If application code attempts to delete a parent
row that has child rows, PostgreSQL raises a foreign key violation immediately. No cascade
is possible — a single `Repo.delete(merchant)` cannot silently destroy years of payment
history. This is a defence-in-depth layer: even a developer running raw SQL cannot orphan
audit-trail records accidentally.

The tables that grow monotonically as a result — deactivated routing rules, revoked keys,
voided invoices — are managed by archival partitioning at scale. The storage cost is
accepted as the price of a complete audit trail.

---

## 10. Observability

### The challenge

A payment that takes 8 seconds instead of 2 is a problem. A payment that silently fails
to reach the merchant's webhook is a problem. A ledger entry that never materialised because
an Oban job was stuck is a problem. Without structured observability, these problems surface
as merchant support tickets days after they occur.

### Structured logs with PII constraints

All logs are emitted as structured JSON in staging and production, and as human-readable
lines in development. The structured format is indexed by Loki, making queries against
`merchant_code`, `trace_id`, `request_id`, or `event_type` fast across millions of lines.

A PII constraint is enforced in code and in code review: **customer MSISDNs, names, email
addresses, and card numbers are never logged**. The rationale is regulatory (PCI-DSS, GDPR)
and operational — log data is often less tightly controlled than the main database.
`merchant_code` and `payment_id` provide enough context to trace a payment in support
without exposing customer identity.

Structured log fields follow a consistent schema across all services. `trace_id` propagates
through Oban jobs via `metadata`, through Karafka consumers via the event envelope, and
through provider adapter calls via request context. A support engineer can follow a payment's
full lifecycle — from the merchant's API call through dispatch, provider callback, ledger
entries, and webhook delivery — using a single trace ID in the log query.

### Distributed traces and the BEAM advantage

Phoenix endpoints, Oban workers, and Broadway consumers all emit OpenTelemetry spans,
collected by Grafana Alloy and forwarded to Tempo. This means a slow payment can be traced
to the specific database query, the specific Oban job, or the specific provider HTTP call
that caused the latency.

The BEAM's lightweight process model means observability is cheap: each request runs in its
own BEAM process, and per-process metadata (merchant code, trace ID, mode) is set once and
available to all logging calls within that process lifetime without threading concerns.

---

## 11. Circuit Breakers and Provider Resilience

### The challenge

External PSP calls — to MTN MoMo, Telecel Cash, AirtelTigo Money — are the most
failure-prone part of the system. Provider APIs go down, become slow, or return 503s during
peak hours. Without a circuit breaker, the routing engine keeps dispatching payment attempts
to a provider that cannot respond, burning every payment's retry budget against a wall,
introducing minutes of latency per payment, and degrading throughput for merchants whose
customers happen to be on the failing network.

The problem compounds at scale. If 40% of payments are on MTN and MTN is degraded, 40%
of all in-flight payments will queue against a timing-out adapter. Oban job queues back up.
The `:payments` queue fills. Healthy providers' payments are delayed because worker
concurrency is exhausted serving stuck MTN attempts. One provider's incident becomes a
platform-wide incident.

### Why retrying without a circuit breaker makes it worse

The intuitive response to a provider failure is "retry harder." This is counterproductive.
A provider returning 503s is already overloaded. Retrying immediately adds to the load on
a system struggling to recover. The thundering-herd effect — dozens of Oban workers all
retrying simultaneously when the provider comes back — can push a recovering provider back
into failure.

The idempotency token (§7) means retries are safe from a correctness standpoint. The
problem is not correctness; it is throughput. Spending retry capacity against a provider
that is 95% likely to fail again in the next thirty seconds is wasteful when a fallback
provider — or a graceful decline with an accurate error — would serve the merchant better.

### The circuit breaker pattern

A circuit breaker wraps each provider's adapter calls with three states:

```
CLOSED     Normal operation. Requests pass through. Failures are counted.
           → Opens when failure rate exceeds threshold in a rolling window.

OPEN       Requests fail immediately without attempting the provider.
           → Half-opens after a probe interval (e.g. 60 seconds).

HALF-OPEN  A single probe request is attempted.
           → If it succeeds: transitions to CLOSED, counters reset.
           → If it fails: transitions back to OPEN, probe interval resets.
```

Each provider gets its own circuit — MTN's circuit opening does not affect Telecel's.
State lives in ETS, local to the Core node. A node restart intentionally resets all
circuits to CLOSED: providers get a fresh chance after a restart, which is correct
behaviour. If Core ever scales to multiple nodes, per-node ETS remains acceptable —
each node trips its own circuit independently, which provides the same protection
without coupling circuit decisions to a Redis round-trip.

The routing engine checks the circuit state **before** resolving a provider for dispatch.
A provider whose circuit is OPEN is treated as unavailable: the routing engine moves to
the next eligible rule in the priority order, or returns an error if no alternatives exist
for the payment method. For MoMo payments — where the provider is MSISDN-deterministic
and there is no cross-network alternative — an open circuit produces a clean, early decline
(`provider_unavailable`) rather than a timed-out attempt that holds up merchant checkout.

### The failure classification problem

Not every failure should increment the circuit breaker's counter. A `422 Unprocessable
Entity` from MTN means the payload was malformed — this is a programming error, not a
provider outage. Incrementing the circuit counter on a 422 would cause the breaker to open
due to bugs in Yagye's own code, incorrectly flagging a healthy MTN as degraded.

The classification rule:

| Response | Counts toward circuit? | Reason |
|---|---|---|
| TCP timeout / connection refused | Yes | Provider is unreachable |
| 503 Service Unavailable | Yes | Provider is explicitly degraded |
| 500 Internal Server Error | Yes | Provider has an internal fault |
| 422 / 400 | No | Payload error — Yagye's responsibility |
| 401 / 403 | No | Credential error — ops must rotate keys |
| 2xx | No, resets counter | Success |

This classification is enforced at the `ProviderAdapter` behaviour boundary. Each adapter
maps its provider-specific error responses to one of three outcomes before returning to the
routing engine: `:ok`, `:payload_error` (non-circuit), or `:provider_error` (circuit).

### The relationship to the FallbackNode

The visual routing builder (§6) includes a `FallbackNode` that enterprise merchants
configure for card payments. The FallbackNode and the circuit breaker are complementary,
not duplicative:

- The **FallbackNode** is a merchant-configured policy: "if my primary acquirer fails on
  this transaction, try my secondary." It operates at the routing-graph evaluation layer
  and is only relevant for card payments with multiple eligible providers.
- The **circuit breaker** is a platform-level protection: "this provider is currently
  unresponsive — do not attempt it at all." It operates before routing-graph evaluation
  and applies to all merchants and all payment methods.

A FallbackNode pointing to a provider whose circuit is open will still receive a fast
rejection, not a slow timeout.

### Current implementation status

The circuit breaker is **not yet implemented** (P22 item). Today, provider failures
propagate as full Oban retries with exponential backoff (`max_attempts: 3`), and
`ReconciliationWorker` closes the loop on ambiguous outcomes after the fact. This is
adequate at current transaction volume and while operating a single primary PSP model.

The trigger for implementation is either: (a) MTN MoMo incident causes measurable queue
backup that affects cross-merchant payment latency, or (b) the enterprise orchestration
model (P13+) brings multiple card acquirers online and the routing engine must make
intelligent real-time provider selection. The `:fuse` Elixir library implements the
standard breaker pattern with ETS-backed state and is the planned integration point.

---

## 12. Rate Limiting

### The challenge

A PSP API serves multiple merchants through a shared Oban job queue, shared database
connection pool, and shared provider adapter concurrency. A single merchant issuing 10,000
payment requests per second — deliberately or due to a buggy integration — degrades
response times for all other merchants. At the extreme, a runaway merchant can exhaust the
database connection pool entirely, causing timeouts for unrelated merchants.

There is also a security dimension. Without rate limiting, brute-forcing an API key prefix
is a viable attack. A leaked key prefix combined with a high-speed enumeration attempt
could identify valid keys from SHA-256 hash timing differences if the endpoint accepts
unlimited requests.

### The two-tier implementation

Rate limiting is implemented as a Plug in the `:v1` pipeline — it runs for every request
after `AuditLog` and before `Authenticate`. This placement is deliberate: the limiter
runs at IP level before authentication, so unauthenticated burst traffic is shed before
the more expensive database lookups of authentication occur.

The rate limiter (`YagyeCore.Shared.RateLimiter`) uses a fixed-window counter with
two-tier storage:

**Primary tier — Redis:**
```
Key format: "rl:{ip}:{60-second-window}"
TTL: 120 seconds (two windows, to handle clock skew between nodes)
Mechanism: INCR + EXPIRE in a pipeline (atomic at the Redis level)
```

Each request atomically increments the counter for the current 60-second window. If the
count exceeds the limit (default: 1,000 requests per 60 seconds per IP), the plug returns
`429 Too Many Requests` with the standard error envelope and halts the connection:

```json
{ "error": { "code": "rate_limited", "message": "Too many requests — slow down and retry" } }
```

**Fallback tier — ETS:**
When Redis is unavailable, the rate limiter falls back to a node-local ETS table. The
tradeoff is stated explicitly in the module: the effective ceiling becomes `limit × N nodes`
rather than `limit`, because each node counts independently. For a three-node cluster, a
single IP could theoretically send 3,000 requests per minute in the worst case. This is
accepted: the alternative — refusing all requests when Redis is unavailable — is worse for
availability. The ETS table is purged every 60 seconds by the `RateLimiter` GenServer to
prevent unbounded memory growth.

### What the current implementation does not cover

**Per-key rate limiting.** The current limiter uses the client's IP address as the
bucket key. This has two gaps:

1. A merchant routing their API traffic through a corporate NAT — common for enterprise
   integrations — will share a bucket with every other merchant behind the same IP. A
   buggy integration at one company will affect all companies sharing that NAT's public IP.

2. A merchant with multiple servers at different IPs gets `limit × server_count` effective
   quota, which is higher than intended.

The correct model for a production PSP is per-API-key rate limiting, with separate buckets
for different endpoint categories:

```
Payment creation:   300 req/min  (expensive: DB write + provider call)
Payment reads:      1000 req/min (cheap: DB read + serialise)
Webhook management: 60 req/min   (administrative, low frequency expected)
```

Because the limiter runs before `Authenticate`, the API key is not yet resolved when
the rate check executes — `conn.assigns[:merchant_id]` is nil. Per-key limiting would
require moving `RateLimit` after `Authenticate` in the pipeline, or having the plug
inspect the raw `Authorization` header itself. The current IP-level implementation was
chosen as a first layer of defence. Per-key limiting is the planned P22 upgrade.

**Rate limit headers.** The standard `X-RateLimit-Limit`, `X-RateLimit-Remaining`, and
`X-RateLimit-Reset` response headers are not yet emitted. These allow merchant integrations
to implement client-side backoff intelligently rather than discovering the limit by hitting
it. They are low-cost to add once the per-key model is in place.

---

## 13. Webhook Delivery Reliability

### The challenge

Merchant webhooks are fundamentally different from internal Oban jobs. An Oban job
communicates between two parts of Yagye's own infrastructure — both sides are under
Yagye's control and can retry indefinitely. A webhook delivery communicates to a
merchant's server, which may be: temporarily down for a deploy, behind a corporate firewall
that times out silently, running an SSL certificate that expired, or intentionally offline
during maintenance.

A naive implementation — fire the HTTP request and log success or failure — leaves merchants
unable to replay missed events. Any downtime on the merchant's side creates a permanent gap
in their integration. A PSP that cannot guarantee delivery is not useful as an integration
platform.

### The delivery architecture

Webhook delivery uses a dedicated RabbitMQ exchange and per-merchant queues, consumed by
a Broadway pipeline (`DeliveryPipeline`). This separation from Oban is intentional:

- Oban processes Yagye's internal work (payment dispatch, settlement sweeps). Its queue
  depth and worker concurrency are sized for internal workloads.
- RabbitMQ processes outbound merchant communication. Its queue depth can grow
  independently if a large batch of webhooks needs to be delivered, without affecting
  internal job processing.

The event flow from a payment success to a merchant's webhook:

```
1. payment.succeeded outbox event written (atomically with the Payment row)
2. OutboxRelayWorker picks it up → enqueues WebhookDispatchWorker (Oban)
3. WebhookDispatchWorker fans out to matching endpoints → publishes to RabbitMQ
4. DeliveryPipeline (Broadway) consumes from RabbitMQ → attempts HTTP POST
5. Result recorded in merchant_webhook_deliveries
6. webhook.delivery.attempted outbox event → Redpanda → Portal projection
```

### The retry schedule

Failed deliveries use a staggered Oban retry schedule rather than RabbitMQ requeue. The
reason: RabbitMQ requeue would re-attempt immediately, creating a tight loop against an
endpoint that just failed. Oban's `scheduled_at` parameter delivers the retry at a
controlled time:

```
Attempt 1: immediate (original Broadway delivery)
Attempt 2: +10 seconds
Attempt 3: +60 seconds
Attempt 4: +10 minutes
Attempt 5: +1 hour
After attempt 5: permanently failed — no further retries
```

The 5-hour total window matches the industry standard (Stripe's retry window is 72 hours,
but their event volumes and merchant SLAs differ). The window can be widened at P22 as
real merchant feedback provides calibration data.

### Failure classification and retry behaviour

The current implementation treats all failures identically: any non-2xx response or
transport error produces state `"failed"`, and `schedule_retry` is called for every
failed delivery up to `@max_attempts` (5):

```elixir
{:ok, %{status: status}} when status in 200..299 -> {"delivered", ...}
{:ok, %{status: status}} -> {"failed", ...}       # any non-2xx — 4xx and 5xx both
{:error, reason}         -> {"failed", ...}       # transport error
```

A `4xx` response is not retried — the merchant's server received the request and
explicitly rejected it. Retrying the same payload against the same endpoint will produce
the same rejection. The delivery is marked permanently failed on the first attempt.

A `5xx` or transport error (connection refused, timeout, DNS failure) is retried on the
full schedule — these are transient conditions that may resolve between attempts.

This distinction is enforced in `schedule_retry/4`:

```elixir
# 4xx — explicitly rejected; no retry
defp schedule_retry(_task, _attempt, _endpoint_public_id, status)
     when is_integer(status) and status in 400..499, do: :ok

# 5xx / transport error (status nil) — retried on exponential schedule
defp schedule_retry(task, attempt, endpoint_public_id, _status) do ...
```

### Automatic endpoint disablement

An endpoint that accumulates 50 consecutive failures is automatically disabled
(`endpoint.active = false`). `WebhookDeliveryRetryWorker` skips disabled endpoints — there
is no point scheduling further retries against an endpoint that has not responded in 50
attempts. The merchant receives an in-portal alert and must re-enable the endpoint after
fixing the underlying issue.

The 50-failure threshold is deliberately high. A merchant's server rebooting during a
deploy might fail 5–10 deliveries before coming back online. Disabling at that threshold
would be too aggressive. 50 consecutive failures spanning the full retry schedule (roughly
2 hours of silence) is a signal of a structural problem, not transient noise.

### HMAC signing and replay protection

Every webhook delivery includes:

```
X-Yagye-Signature: sha256={HMAC-SHA256 of the payload, signed with endpoint secret}
X-Yagye-Delivery:  {unique delivery UUID per attempt}
X-Yagye-Timestamp: {Unix seconds at delivery time}
X-Yagye-Event:     {event type, e.g. "payment.paid"}
```

The signing secret is stored encrypted at rest (AES-256-GCM via Vault) and decrypted
per delivery. It is never logged. The secret is generated at endpoint creation time and
shown once in the portal — the same one-time-display policy as API keys.

Merchants verify the signature on inbound webhooks:

```python
expected = hmac.new(secret, payload_bytes, hashlib.sha256).hexdigest()
assert hmac.compare_digest(f"sha256={expected}", request.headers["X-Yagye-Signature"])
```

The `X-Yagye-Timestamp` header allows merchants to reject replayed deliveries older than
a tolerance window (typically 300 seconds). This prevents an attacker who captures a valid
webhook from replaying it hours later against a merchant's idempotent order-processing
endpoint.

### The portal delivery log

Every attempt — successful or failed — is projected into `portal_webhook_deliveries` via
the `webhook.delivery.attempted` outbox event and the Karafka consumer pipeline. The portal
shows merchants a full delivery log per endpoint: request headers, response status, response
body (truncated to 4KB), duration in milliseconds, and retry schedule for failures. A
merchant debugging a failed integration does not need to contact Yagye support — the
delivery log contains everything needed to diagnose a misconfiguration.

---

## End-to-End: How It All Connects

A single payment touches every layer documented here:

```
1. IDENTITY          → merchant's API key carries mode + merchant_id
2. API CONTRACT      → VerifyMode rejects mode mismatch; OpenApiSpex validates body
3. FINANCIAL         → integer pesewas arrive; idempotency key claimed in same DB txn
4. BOUNDED CONTEXT   → Payments context creates payment; Routing context selects provider
5. MODE ISOLATION    → SimulatorAdapter receives the HTTP call in dev; real adapter in live
6. MESSAGING         → outbox_messages written atomically with payment row (see messaging doc)
7. FINANCIAL         → ledger postings written on webhook callback; balance cache updated
8. ROUTING           → routing_configuration_id locked onto payment_attempts row (immutable)
9. PORTAL READ MODEL → projection worker upserts portal_payments with version fencing
10. SETTLEMENT       → settlement batch accumulates merchant_payable; SoD approval required
11. RECONCILIATION   → MTN timeout handled via idempotency_token + ReconciliationWorker
12. OBSERVABILITY    → trace_id spans the full journey in Tempo; Loki indexes the events
```

No single one of these layers can be removed without breaking a property the system must
provide — financial correctness, audit completeness, developer safety, operational clarity,
or regulatory compliance. That is the test of justifiability: every piece earns its place
by solving a problem that would remain unsolved without it.
