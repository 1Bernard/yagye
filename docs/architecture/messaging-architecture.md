# Messaging Architecture: A Solutions Architect's Walkthrough

**Last updated:** 2026-12-09

> **Related references**
> - ADR-0008 — PostgreSQL-Backed Idempotency State Machine
> - ADR-0012 — Oban for Background Job Processing
> - ADR-0014 — Transactional Outbox for Domain Event Emission
> - ADR-0025 — RabbitMQ + Broadway for Outbound Webhook Delivery
> - [`system-architecture-walkthrough.md`](./system-architecture-walkthrough.md) — ledger, transit accounts, double-entry

---

## Why messaging exists in this system at all

Yagye is a Payment Service Provider. That means it sits at the intersection of four
systems it does not control: mobile money networks (MTN, Vodafone, AirtelTigo),
banking rails, merchant servers receiving webhooks, and the Portal used by ops and
merchants. Each of those systems can fail, slow down, or return ambiguous responses
at any moment, independently of the others.

A naive synchronous design — handle the HTTP request, call the provider, write the
database, respond — has a catastrophic failure profile. If the process crashes
after calling the provider but before writing to the database, the customer was
charged but no payment record exists. If the database write succeeds but the
provider call times out with no clear outcome, the system cannot tell "did this
payment succeed?" without calling the provider again. If the portal database is a
read replica of the core database, any schema change on Core breaks the Portal.

The messaging architecture exists to solve one root problem: **how do you make a
system that moves money behave correctly when any individual component can fail at
any point?**

The answer is four interlocking layers, each responsible for a different kind of
work:

```
Oban           →   internal domain work (settlement, reconciliation, projections)
Outbox         →   the bridge between a database transaction and a message
Redpanda       →   cross-service event log (Core → Portal, Core → data lake)
RabbitMQ       →   outbound webhook delivery to merchant servers
```

None of these layers is redundant. Each exists because the others genuinely cannot
do its job. The sections below explain each one as a problem first, then a solution.

---

## Layer 1 — Oban: "What if Core crashes while dispatching a payment?"

### The challenge

A payment request arrives. Core validates the request, creates a payment record,
and needs to call the mobile money provider. The provider call is asynchronous —
it may take 10–30 seconds. Core cannot hold the HTTP connection open while waiting.

**Option A — spawn a Task or GenServer:**

```elixir
# After inserting the payment record
Task.start(fn -> MoMoAdapter.charge(payment) end)
```

This works until Core restarts. The `Task` lives in the BEAM VM process tree. When
Core stops, the task disappears — no record of it, no retry, no way to pick it up
after restart. For a notification email this is acceptable. For a financial charge,
it is not.

**Option B — a message broker (RabbitMQ, Kafka) from day one:**

Durable, battle-tested, handles high throughput. The problem is operational
overhead: before the first merchant is onboarded, the team would need RabbitMQ HA
clusters, dead-letter queue conventions, consumer group management, and all of the
at-least-once delivery semantics handled in application code. The complexity ceiling
is high before there is any traffic to justify it.

**Option C — Oban, a PostgreSQL-backed job queue:**

A payment record and its dispatch job are inserted in the **same database
transaction**:

```elixir
Ecto.Multi.new()
|> Multi.insert(:payment, Payment.changeset(attrs))
|> Multi.insert(:job, fn %{payment: p} ->
     ProviderDispatchWorker.new(%{payment_id: p.id})
   end)
|> Repo.transaction()
```

If the transaction rolls back — because the payment was invalid, or because
Postgres rejected the insert — the job does not exist. If Core crashes one
millisecond after the commit, the job row is still in `oban_jobs`. When Core
restarts, Oban picks up unfinished jobs automatically. No job is ever silently
dropped.

### Why this is the right choice for internal work

The key property is **atomicity with the domain state**. Oban jobs are rows in the
same Postgres database that holds payments, settlements, and ledger entries. This
means a rollback on the domain side automatically rolls back the job. There is no
scenario where a job exists for a payment that does not exist.

This matters specifically in financial work. Settlement processing, reconciliation
runs, reserve releases, and ledger integrity audits all need to be tightly coupled
to the state they operate on. Decoupling them to an external broker before you have
the transaction semantics right is building the second floor before the foundation
is set.

### Edge case: the provider returns an ambiguous response

The mobile money provider times out. Core does not know if the charge was applied
or not. The `ProviderDispatchWorker` has `max_attempts: 3`. On the second attempt,
it calls `MoMoAdapter.check_status/1` before retrying the charge. If the status
check shows the original charge succeeded, the worker marks the payment succeeded
and stops. If it shows the charge did not reach the provider, it retries the
charge. This is the **at-least-once delivery + idempotent retry** pattern at the
provider layer: retry is safe because the provider's idempotency key (the
payment's `public_id`) prevents a double charge.

### Edge case: settlement processing during peak volume

At end of month, thousands of settlement batches need processing simultaneously.
Oban queues are declared with explicit concurrency limits:

```elixir
# config.exs
queues: [
  payments: 20,
  settlement: 5,
  reconciliation: 2,
  webhooks: 10,
  projections: 15
]
```

Settlement processing is bounded at 5 concurrent workers. This prevents settlement
jobs from starving the payments queue during peak load. The queue is the knob —
turning it up or down requires a config change and a rolling restart, not a schema
change.

---

## Layer 2 — Transactional Outbox: "What if Core crashes between the DB write and publishing to Kafka?"

### The challenge

A payment succeeds. Core needs to tell the Portal. The Portal is a separate Rails
application — it has its own Postgres database and its own Karafka consumers reading
from Redpanda. How does the event reliably reach Redpanda after the Core transaction
commits?

**Option A — dual-write (write to Postgres AND publish to Kafka in the same code path):**

```elixir
{:ok, payment} = Repo.insert(payment_changeset)
KafkaProducer.publish("yagye.payments.v1", payment_event)  # <- crashes here
```

If Core crashes on the second line, the payment exists in Postgres but no event
was published to Kafka. The Portal never learns about it. Settlement aggregation,
merchant dashboard updates, and data lake ingestion all miss this payment.

**Option B — publish inside the database transaction:**

```elixir
Repo.transaction(fn ->
  {:ok, payment} = Repo.insert(payment_changeset)
  :ok = KafkaProducer.publish("yagye.payments.v1", payment_event)  # <- succeeds
  # DB transaction rolls back due to unrelated constraint
end)
```

The Kafka message was sent. The DB transaction rolled back. The event describes a
payment that does not exist. Downstream consumers process a ghost event.

There is no distributed transaction spanning a database and a message broker. Both
approaches have a failure window that cannot be closed.

### The solution: write the event to the database first

The outbox pattern removes Kafka from the transaction entirely. The domain state
change and the event record are written to the same Postgres database in one
transaction:

```elixir
Ecto.Multi.new()
|> Multi.update(:payment, Payment.succeed_changeset(payment))
|> Multi.insert(:event, fn %{payment: p} ->
     Outbox.build_changeset(p, "payment.succeeded", %{
       public_id: p.public_id,
       amount: p.amount,
       merchant_id: p.merchant_id,
       destination: "kafka:yagye.payments.v1"
     })
   end)
|> Repo.transaction()
```

A separate process — `OutboxRelayWorker`, running as an Oban cron every minute —
reads unpublished rows from `outbox_messages WHERE published_at IS NULL ORDER BY id`
and publishes each one to its destination (Redpanda topic, or dispatch to an
internal Oban worker). It marks the row `published_at = now()` on success.

### Why bigserial instead of UUIDv7 on outbox_messages.id

The relay reads `WHERE published_at IS NULL ORDER BY id LIMIT 500`. A bigserial
gives a dense, monotonically increasing sequence. If the relay processes IDs
1–500 and marks them published, the next read starts cleanly at ID 501.

A UUID or UUIDv7 column requires a secondary index for the same query, and "dense
monotonic" cannot be asserted on UUIDs — two rows inserted in the same millisecond
can sort in either order depending on the random bits. `outbox_messages.id` is the
one place in the schema where bigserial is the deliberate, correct choice.

### Edge case: relay crashes mid-batch

The relay reads 500 rows, publishes 350, then Core crashes. On restart, the same
500 rows are still `published_at IS NULL` — the relay re-publishes all 500. The 350
that were already published to Redpanda are published a second time.

This is at-least-once delivery. Downstream consumers must be idempotent. Every
Redpanda consumer (the Portal's Karafka workers) deduplicate on `event_id`, a
UUIDv7 that is stable across relay retries. The second delivery of the same
`event_id` is detected and skipped.

### Edge case: adding a new consumer (the data lake at P22)

When the data lake is introduced, it needs to receive all historical payment events
from the beginning. Because Redpanda is an append log, the data lake consumer starts
at offset 0 and reads forward. Core's outbox relay does not change — it continues
publishing to `yagye.payments.v1` exactly as before. The new consumer group
(`data_lake`) maintains its own offset pointer independently.

Compare this to the alternative (Oban jobs per consumer): adding the data lake would
require modifying `OutboxRelayWorker` to insert a new Oban job type for every event.
Every existing event in the relay's history would not be replayable — Oban jobs are
gone once processed.

---

## Layer 3 — Redpanda: "How does the Portal stay in sync with Core?"

### The challenge

The Portal is a separate Rails application with its own database. It shows merchant
dashboards, settlement tables, webhook delivery logs, and reconciliation reports.
All of this data originates in Core.

**Option A — shared database (Core and Portal read from the same Postgres):**

One database, no messaging needed. This is how many payment systems start. The
problems compound as the system grows:
- A Core schema migration (adding a column, renaming a table, changing an enum)
  can break Portal queries immediately, in production, without any Portal deploy.
- The Portal's read patterns (dashboard aggregations, filtered lists, pagination)
  compete with Core's write patterns (payment inserts, ledger updates) on the same
  connection pool.
- The Portal cannot have its own read models optimised for display — it must query
  the Core schema as-is.

**Option B — HTTP webhooks from Core to Portal:**

Core calls `POST portal.internal/events/payment-succeeded` after every payment.
This couples Core's write path to Portal's availability. If Portal is deploying,
restarting, or slow, Core's payment processing is blocked or risks timeouts. The
retry semantics are complex — Core would need to implement its own retry queue for
Portal webhooks, which is exactly what the outbox already solves.

**Option C — Redpanda (Kafka-compatible event log):**

Redpanda is an append-only log. Core publishes events (via the outbox relay) to
named topics. The Portal runs Karafka consumers that read those topics and maintain
its own read-model tables in its own Postgres database.

### Why an append log rather than another work queue

The fundamental difference between a work queue (Oban, RabbitMQ) and an append log
(Redpanda/Kafka) is **what happens after a message is consumed**.

In a work queue, a message is claimed by one worker and deleted after processing.
If a second consumer needs it, the producer must have known about that consumer at
publish time and inserted a second job.

In an append log, messages are never deleted (until a retention policy removes them).
Every consumer group maintains an independent offset pointer. The Portal's Karafka
consumer group reads `yagye.payments.v1` at its own pace. The data lake's consumer
group reads the same topic at its own pace. Neither knows the other exists.

This is the property that makes the outbox → Redpanda path correct for cross-service
communication: the number of consumers is not a producer concern.

### Why partitioning by merchant_id matters

Redpanda partitions topics. Within a partition, messages are ordered and sequential.
Every event in the Yagye system is published with `partition_key: merchant_id`.

This guarantees that all events for a given merchant arrive at the Portal in the
order they occurred on Core. If a payment succeeded at 14:03 and was settled at
14:08, the Portal's Karafka consumer always processes `payment.succeeded` before
`settlement.applied` for that merchant — even if Core's relay published them on
different relay cycles.

Without partitioning by merchant, two events for the same merchant could arrive
out of order if they land on different partitions. A settlement event processed
before its payment event would create a projection inconsistency.

### Edge case: Portal is down for 6 hours during a payment surge

A Black Friday sale generates 50,000 payments in an afternoon. The Portal is taken
down for a database migration. The Karafka consumer group stops consuming. Redpanda
accumulates 50,000 unread messages on `yagye.payments.v1` for the Portal's group.

When the Portal restarts, Karafka resumes from the last committed offset and
processes all 50,000 events in order. The merchant dashboard catches up completely.
No events are lost. Core's payment processing was never aware the Portal was down.

This would not be possible with any synchronous approach. It is the core value
proposition of a durable append log over an HTTP call.

---

## Layer 4 — RabbitMQ + Broadway: "How do merchant webhook endpoints get notified?"

### The challenge

A payment succeeds. The merchant has 8 active webhook endpoints subscribed to
`payment.paid`. Core needs to POST the event to all 8 URLs — with HMAC signing,
retry semantics, delivery logging, and dead-letter handling.

**Option A — an Oban job per endpoint, inserted in the domain transaction:**

```elixir
# Inside the payment.succeeded processing
Enum.each(endpoints, fn ep ->
  WebhookDeliverWorker.new(%{endpoint_id: ep.id, ...})
  |> Oban.insert()
end)
```

For 8 endpoints this works fine. For a merchant with 50 endpoints, the domain
transaction inserts 50 `oban_jobs` rows while holding write locks. At high volume
(1,000 payments per hour × 50 endpoints = 50,000 jobs per hour), `oban_jobs` grows
at a rate that competes directly with Core's internal settlement and reconciliation
workers. The `:webhooks` queue now shares Postgres connection pool capacity with
`:settlement` and `:projections`. A burst of webhook delivery demand slows
everything else.

**Option B — Task.Supervisor with HTTP pools:**

```elixir
Task.Supervisor.async_stream(supervisor, endpoints, fn ep ->
  Req.post(ep.url, body: payload)
end, max_concurrency: 20)
```

No persistent state. If Core restarts mid-delivery, in-flight tasks vanish. No
retry, no dead-letter, no delivery record. Unacceptable for a system that shows
merchants their webhook delivery history in the Portal.

**Option C — RabbitMQ as transport, Broadway as consumer, Oban for retry scheduling:**

`WebhookDispatchWorker` (an Oban job) fans out: for each active endpoint subscribed
to the event, it publishes one delivery task to `yagye.webhooks.delivery`:

```elixir
MerchantWebhooks.dispatch_event(merchant_id, merchant_code, event_type, event_id, mode, payload)
# → for each active endpoint: RabbitMQ.Publisher.publish(task)
```

A Broadway pipeline (`DeliveryPipeline`) consumes from that queue with:
- `concurrency: 10` processor slots
- `prefetch_count: 20` QoS (at most 20 in-flight messages per consumer)

The pipeline does the actual HTTP POST. It **always acks the RabbitMQ message**
regardless of whether the HTTP call succeeded or failed.

### Why always-ack (not reject-and-requeue)

RabbitMQ's `reject_and_requeue` immediately puts a failed message back at the
head of the queue and delivers it again — immediately, at full concurrency, with
no backoff. For a webhook endpoint that is returning 500s, this creates a tight
loop: 20 in-flight deliveries, all failing in 5 seconds, all requeued, all
re-delivered, cycling at ~4 retries per second per endpoint indefinitely.

The always-ack approach decouples delivery from retry. After a failure, the
Broadway processor enqueues a `WebhookDeliveryRetryWorker` Oban job:

| Attempt | Delay before next attempt |
|---------|--------------------------|
| 1 → 2  | 10 seconds               |
| 2 → 3  | 60 seconds               |
| 3 → 4  | 10 minutes               |
| 4 → 5  | 1 hour                   |
| 5      | Exhausted — no retry     |

The retry worker fetches the endpoint's **current URL** from the database before
re-publishing to RabbitMQ. If the merchant updated their webhook URL between the
first failure and the first retry, the retry goes to the correct new URL. No queue
manipulation needed.

### Why Broadway over raw AMQP consumers

Broadway is an Elixir library built on GenStage. It gives:
- Bounded concurrency (you configure how many processors run simultaneously)
- Demand-based flow control (processors pull messages as they become ready, rather
  than a broker pushing at full rate)
- Automatic acknowledgement on successful processing, nack on crash
- Telemetry integration out of the box

A raw AMQP consumer would require implementing all of this by hand. Broadway also
handles the connection recovery logic when RabbitMQ is restarted or the connection
drops — the pipeline reconnects and resumes consumption automatically.

### Edge case: one merchant's endpoint goes down during a payment surge

Merchant A processes 500 payments in an hour. They have 10 active endpoints. One
endpoint (their analytics vendor) starts returning 503s.

The DeliveryPipeline processes 5,000 delivery tasks (500 × 10). The 500 tasks for
the analytics endpoint all fail. Each failure enqueues a `WebhookDeliveryRetryWorker`
Oban job with a 10-second delay. The other 9 endpoints' 4,500 tasks succeed
immediately.

After 10 seconds, 500 retry jobs fire. If the analytics endpoint is still down,
500 more retry jobs are enqueued with 60-second delays. This continues through
5 attempts. After attempt 5, `update_endpoint_failures/2` has incremented
`consecutive_failures` 5 times. At 50 consecutive failures, the endpoint is
automatically disabled.

Merchant A's other 9 endpoints were never affected. Core's internal settlement and
reconciliation workers were never affected — `oban_jobs` received 500 retry entries,
not 500 delivery entries competing in the same queue as internal workers.

### Edge case: Broadway crashes mid-delivery

Broadway processes a delivery task. The HTTP POST to the merchant's server succeeds.
Before Broadway can ack the RabbitMQ message, Core crashes. On restart, RabbitMQ
redelivers the unacked message. Broadway processes it again — a second HTTP POST
goes to the merchant.

This is at-least-once delivery. The merchant receives the same event twice with
different `X-Yagye-Delivery` headers but identical event `id` fields. The merchant's
obligation is to implement idempotency keyed on the event `id`, not the delivery
header. This is documented explicitly in the API reference.

Yagye's internal records are protected: `record_delivery` upserts on
`(endpoint_id, event_id, attempt)` — the second delivery attempt updates the
existing row rather than creating a duplicate.

### Edge case: 100,000 delivery tasks from a single merchant event spike

A large merchant enables all 50 endpoints and processes 2,000 payments in 30
minutes. `WebhookDispatchWorker` publishes 100,000 tasks to
`yagye.webhooks.delivery`. The queue depth spikes to 100,000.

The Broadway pipeline consumes at 10 concurrent processors × 20 prefetch =
200 tasks in flight at any moment. With a 5-second timeout per delivery, the
throughput ceiling is roughly 40 deliveries per second. 100,000 tasks drain in
~42 minutes. During this time:

- Core's payment processing continues at full speed (no Oban queue pressure)
- The settlement queue continues at full speed (no shared Postgres write contention)
- The delivery queue drains steadily in the background
- The merchant's Portal dashboard shows delivery status updating in real time (via
  Redpanda events emitted by the pipeline after each delivery attempt)

None of this requires manual intervention.

---

## The Idempotency System: "What if the client retries a successful payment request?"

### The challenge

The yagye_store frontend sends `POST /v1/checkout-sessions`. The network times out.
The client does not know if the session was created. It retries. Without idempotency,
the customer now has two checkout sessions — both potentially charged.

**Option A — Redis TTL key:**

Store the idempotency key in Redis with a 24-hour TTL. Fast, simple. The problem:
Redis is not Postgres. Its durability guarantees depend on persistence configuration.
If Redis restarts without persistence, all in-flight idempotency keys are lost.
A client whose first request was processed but whose key was lost would create a
duplicate on retry. Idempotency state needs the same durability guarantee as the
payments themselves.

**Option B — provider passthrough:**

Forward the client's idempotency key to the mobile money provider. The provider
deduplicates at their end. The problem: idempotency is now provider-dependent.
Different providers have different key TTLs, different error responses, and
different scoping rules. The Yagye API would behave differently depending on which
provider the payment routes to. This is not acceptable for a PSP whose contract
with merchants is consistent behaviour across all providers.

**Option C — PostgreSQL state machine:**

Idempotency keys are rows in `idempotency_keys` with an explicit state machine:

```
(no record) ──claim──► in_progress ──complete──► completed
                              │
                              └──fail──► failed
```

The claim is an atomic `INSERT ... ON CONFLICT DO NOTHING`. Two concurrent
requests with the same key race to insert. One wins (gets `in_progress`). The
other finds no row was inserted, reads the existing row, and returns 409
`idempotency_in_progress`.

After the controller successfully creates the checkout session, it calls
`Idempotency.complete/5`, which stores the response body and status code and
transitions the key to `completed`. Future requests with the same key read the
stored response and return it verbatim with an `Idempotency-Replayed: true` header.
The underlying operation is never re-executed.

### The four scenarios, in practice

These were verified against the live system:

**Scenario 1 — no key sent:**
Two identical requests → two distinct checkout sessions (`cks_01a25a9c-0cb`
and `cks_01a25a9c-ea`). No deduplication. The store generates a fresh UUID per
checkout attempt and clients that do not send a key get no guarantee.

**Scenario 2 — same key, retry after 500ms:**
First request: `cks_01a25a9c-0e19` created, key transitions to `completed`.
Second request (500ms later, same key): HTTP 201, `Idempotency-Replayed: true`,
same session ID `cks_01a25a9c-0e19`. The database was not touched. No new session
was created.

**Scenario 3 — same key, concurrent requests (`Promise.all`):**
Two requests fire simultaneously. One wins the atomic claim and processes normally.
The other finds the key already `in_progress`, returns HTTP 409
`idempotency_in_progress`. The client should wait and retry after a brief delay.

**Scenario 4 — same key, different body:**
First request creates the session. Second request sends the same key but a different
`total_amount`. HTTP 422 `idempotency_key_reuse`. The key's fingerprint (SHA-256
of the original request body) does not match the new request. This prevents a
class of bugs where a client accidentally reuses a key across different operations.

### Edge case: the lease expires before the first request completes

A mobile money provider times out after 30 seconds. The idempotency key was claimed
at the start of the request with a 30-second lease (`lease_expires_at`). When the
retry arrives 35 seconds later, the key is `in_progress` but the lease has expired.

The idempotency plug returns 409 `lease_expired` rather than `in_progress`. This
signals to the client that the first request's outcome is unknown — it may have
succeeded or failed. The client should use a new idempotency key for the retry,
which allows the system to attempt the operation fresh without risk of replaying a
state that may be inconsistent.

### Edge case: the key is in `failed` state

If the first request failed (the mobile money provider rejected the charge),
`Idempotency.fail/1` transitions the key to `failed`. Any subsequent request with
the same key returns 422 `previous_attempt_failed`. The client must generate a new
key to retry.

This is intentional. Replaying a `failed` key would re-execute an operation that
previously failed. That may be safe (create a new checkout session) but the system
cannot know that in general — the operation may have failed partway through,
leaving partial state. A new key forces a clean start.

---

## End-to-End: One Payment's Journey Through Every Layer

This traces a single successful mobile money payment from the customer's browser
to the merchant's webhook server, touching every layer described above.

```
Customer browser
    │
    │  POST /v1/checkout-sessions  (Idempotency-Key: uuid-A)
    ▼
CheckoutSessionController
    │
    ├── Idempotency plug claims key uuid-A → in_progress
    │
    ├── CheckoutSessions.create_session/2
    │     └── Repo.transaction
    │           ├── INSERT checkout_sessions
    │           └── INSERT oban_jobs (GenerateUrlTokenWorker)
    │
    ├── Idempotency.complete/5 → stores response, key → completed
    │
    └── 201 Created  {id: "cks_01a25...", url: "https://pay.yagye.com/..."}

Customer completes MoMo payment on checkout page
    │
    │  POST /v1/payments  (from checkout page, internal)
    ▼
PaymentController
    │
    └── Payments.create_payment/2
          └── Repo.transaction
                ├── INSERT payments  (state: pending)
                ├── INSERT ledger_entries  (escrow hold)
                └── INSERT oban_jobs (ProviderDispatchWorker)

ProviderDispatchWorker (Oban :payments queue)
    │
    ├── MoMoAdapter.charge(payment)  → provider accepts
    │
    └── Repo.transaction
          ├── UPDATE payments  (state: succeeded)
          ├── INSERT ledger_entries  (release escrow, credit merchant_payable)
          └── INSERT outbox_messages  (payment.succeeded, destination: kafka:yagye.payments.v1)

OutboxRelayWorker (Oban cron, every minute)
    │
    ├── SELECT outbox_messages WHERE published_at IS NULL ORDER BY id LIMIT 500
    │
    ├── For each outbox message:
    │     ├── KafkaProducer.publish("yagye.payments.v1", envelope)
    │     │       └── Redpanda topic (partition: merchant_id)
    │     │
    │     └── Oban.insert(WebhookDispatchWorker, %{outbox_id: msg.id, envelope: msg.envelope})
    │
    └── UPDATE outbox_messages SET published_at = now()

                        ┌─────────────────────────────────────┐
                        │  Two consumers run in parallel       │
                        └─────────────────────────────────────┘

[Redpanda consumer]                           [Oban :webhooks queue]
Portal Karafka worker                         WebhookDispatchWorker
    │                                             │
    ├── Upserts portal_payments                   ├── Fetches merchant's active endpoints
    ├── Updates merchant dashboard cache          │
    └── Triggers live dashboard push              └── RabbitMQ.Publisher.publish(task)
        (via Solid Cable / ActionCable)                  × (one task per endpoint)

                                              DeliveryPipeline (Broadway)
                                                  │
                                                  ├── Vault.decrypt(signing_secret)
                                                  ├── Build event envelope
                                                  ├── HMAC-SHA256 sign
                                                  ├── Req.post(merchant_url, 5s timeout)
                                                  ├── AMQP.ack(message)
                                                  ├── record_delivery → merchant_webhook_deliveries
                                                  ├── emit_outbox_event → outbox → yagye.webhooks.v1
                                                  │       └── Portal shows delivery log in real time
                                                  │
                                                  └── On failure: WebhookDeliveryRetryWorker (Oban)
                                                        └── Exponential backoff: 10s → 60s → 10m → 1h
```

### What breaks if any single component fails

| Component fails | Impact | Recovery |
|----------------|--------|----------|
| Core process crashes after payment write | `ProviderDispatchWorker` row still in `oban_jobs`; next Core start picks it up | Automatic — Oban |
| Outbox relay crashes mid-batch | Rows re-read on next cron; consumers deduplicate on `event_id` | Automatic — idempotent consumers |
| Redpanda partition unavailable | Portal Karafka consumers pause; resume from offset on recovery | Automatic — Kafka offset semantics |
| Portal is down for hours | Events accumulate on Redpanda; Portal catches up on restart | Automatic — append log |
| RabbitMQ restart | Broadway reconnects and resumes; unacked messages re-delivered | Automatic — Broadway reconnect |
| Merchant webhook endpoint returns 503 | Retry backoff: 10s → 60s → 10m → 1h → exhausted; endpoint disabled at 50 consecutive failures | Automatic — Oban retry |
| Core crashes between HTTP POST and AMQP ack | RabbitMQ redelivers; merchant receives duplicate; merchant must deduplicate on event `id` | At-least-once; documented merchant obligation |

The only scenario that is not automatically recovered is the last one — a duplicate
HTTP POST to a merchant server. This is a fundamental constraint of at-least-once
delivery over a network. Exactly-once delivery to an external HTTP endpoint requires
the external endpoint to participate in a two-phase commit, which cannot be imposed
on third-party merchant servers. The documented contract (deduplicate on event `id`,
not `X-Yagye-Delivery`) is the standard approach used by Stripe, Adyen, and every
major PSP.

---

## Decision Reference: When to Add a New Async Concern

When a new feature requires asynchronous work, the question is which layer it
belongs to.

**Use Oban when:**
- The work is internal to Core (no cross-service boundary)
- The work must be atomic with a domain state change
- The work involves financial state (ledger writes, settlement, reconciliation)
- You need scheduled/cron execution (reserve releases, integrity audits)

**Use the Outbox → Redpanda path when:**
- Another service (Portal, data lake) needs to know about a domain event
- The event may need to be replayed from history
- Multiple consumers need the same event without the producer knowing about them

**Use RabbitMQ → Broadway when:**
- The work involves an outbound HTTP call to an external server
- The delivery volume could spike independently of Core's internal load
- You need high concurrency for I/O-bound work without affecting Postgres queue pressure
- Failed deliveries need retry semantics that are decoupled from the broker

**Add a new Redpanda topic when:**
- A new domain object type (refunds, disputes, payouts) needs its own event stream
- Consumers need to filter by domain type without reading a mixed stream

**Add a new Oban queue when:**
- A new workload has different concurrency and priority requirements from existing queues
- You need to rate-limit a specific class of work independently
