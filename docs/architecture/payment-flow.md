# Payment Lifecycle

**Last updated:** 2026-12-11

This document traces a mobile money payment from the merchant's API call through
to settlement. It is the most important flow in the system — everything else
(invoices, payouts, disputes) is structurally similar but simpler.

---

## End-to-end sequence

```
Merchant client
    │
    │  POST /v1/payments
    │  Authorization: Bearer sk_live_...
    │  Idempotency-Key: abc-123
    │
    ▼
[:v1 pipeline plugs — in order]
    │
    ├─ AuditLog         → writes api_requests row (trace_id, method, path, merchant_id)
    ├─ RateLimit        → checks hammer counter for merchant_id; 429 if exceeded
    ├─ Authenticate     → resolves API key → merchant_id, mode; 401 if invalid/revoked
    ├─ VerifyMode       → asserts request mode matches key mode; 422 if mismatch
    └─ Idempotency      → upserts idempotency_keys row; returns cached response if replay
    │
    ▼
PaymentController.create/2
    │
    ├─ CastAndValidate  → OpenApiSpex validates body against CreatePaymentRequest schema
    │
    ▼
Payments.create_payment(merchant_id, attrs)
    │
    ├─ resolve_customer     → Customers.find_or_create(merchant_id, customer_reference)
    │                          INSERT ... ON CONFLICT DO NOTHING + fetch
    │
    ├─ check_velocity       → VelocityChecker.check(merchant_id, customer_id, attrs)
    │                          Compares amount vs max_single_txn, daily + monthly sums
    │                          Returns :ok or {:error, :single_txn_limit_exceeded | ...}
    │
    ├─ insert_payment       → Ecto.Multi transaction:
    │   │                      INSERT INTO payments (state: "created", ...)
    │   │                      INSERT INTO payment_events (type: "payment.created", ...)
    │   │                      INSERT INTO outbox_messages (event_type: "payment.created", ...)
    │   └─ all three rows commit atomically or roll back together
    │
    └─ Oban.insert(PaymentDispatchWorker, %{payment_id: ...})
           → schedules dispatch job (does not execute it inline)
    │
    ▼
201 Created → merchant receives payment with state: "created"
    │
    │  [async — Oban executes PaymentDispatchWorker]
    ▼
PaymentDispatchWorker.perform/1
    │
    ├─ Routing.evaluate(merchant_id, mode, payment_attrs)
    │   ├─ Fetch merchant-scope rules (if any) by priority
    │   ├─ Evaluate conditions against payment attributes
    │   ├─ If no merchant match: fetch platform-scope rules by priority
    │   └─ Returns {:ok, provider_id} or {:error, :no_matching_route}
    │
    ├─ Providers.resolve_credential(merchant_id, provider_id, mode)
    │   → Fetches encrypted credential from provider_credentials, decrypts via Vault
    │
    ├─ UPDATE payments SET state = "dispatching"
    │   INSERT INTO payment_attempts (state: "pending", ...)
    │   INSERT INTO outbox_messages (event_type: "payment.dispatched", ...)
    │   [single transaction]
    │
    ├─ ProviderAdapter.charge(provider_code, credential, payment_attrs)
    │   → HTTP call to real provider (or gateway_simulator in dev/CI)
    │   → Returns {:ok, %{reference: "...", status: "pending"}}
    │         or {:error, %{code: "insufficient_funds"}}
    │         or {:error, :timeout}
    │
    ├─ [on provider success / pending]
    │   UPDATE payment_attempts SET state = "submitted", provider_reference = "..."
    │   UPDATE payments SET state = "pending_provider"
    │
    └─ [on provider hard failure]
        UPDATE payment_attempts SET state = "failed", failure_code = "..."
        → retry logic: schedule new attempt with backoff if retries remain
           else: UPDATE payments SET state = "failed"
    │
    │  [async — provider sends webhook to /provider-webhooks/:provider_code]
    ▼
ProviderWebhookController.receive/2
    │
    ├─ Verify HMAC signature (provider-specific)
    ├─ Parse provider payload → normalise to internal event shape
    │
    ├─ [on payment success]
    │   Ecto.Multi:
    │   ├─ UPDATE payments SET state = "succeeded", provider_reference = "..."
    │   ├─ UPDATE payment_attempts SET state = "succeeded"
    │   ├─ Ledger.post_payment_succeeded(payment)
    │   │   ├─ INSERT INTO ledger_entries (entry_type: "payment_received")
    │   │   ├─ INSERT INTO ledger_postings × 2:
    │   │   │   DR  settlement_pending        (amount)
    │   │   │   CR  merchant_payable          (amount)
    │   │   └─ UPSERT ledger_balances (materialized balance cache)
    │   ├─ Pricing.calculate_and_record_fee(payment) + Ledger.post_fee(payment, fee_record)
    │   │   ├─ INSERT INTO ledger_entries (entry_type: "fee_charged")
    │   │   └─ INSERT INTO ledger_postings × 2:
    │   │       DR  merchant_payable          (fee_amount)
    │   │       CR  processing_revenue        (fee_amount)
    │   ├─ Reserves.apply_hold_if_configured(payment) + Ledger.post_reserve_hold(payment, hold)
    │   ├─ INSERT INTO outbox_messages (event_type: "payment.succeeded", ...)
    │   └─ Webhooks.enqueue_delivery(merchant_id, "payment.succeeded", payload)
    │       └─ INSERT INTO outbox_messages (type: "webhook.delivery", ...)
    │
    └─ 200 OK to provider (prevents provider retrying)
    │
    │  [async — outbox relay dispatches projection and webhook jobs]
    ▼
OutboxRelayWorker.perform/1
    │
    ├─ Fetches batch of unprocessed outbox_messages
    ├─ Dispatches one Oban job per message:
    │   ├─ ProjectionWorker → updates portal read-model (payments table in portal_db)
    │   ├─ MerchantBalanceProjection → updates proj_merchant_balances
    │   └─ WebhookDeliveryWorker → HTTP POST to merchant's webhook endpoint
    │
    └─ Marks outbox_messages.processed_at = now()
```

---

## State machine

```
created
   │
   └─ PaymentDispatchWorker picks up
          │
          ▼
      dispatching
          │
          ├─ provider returns success/pending
          ▼
      pending_provider
          │
          ├─ webhook: success
          ▼                  ▼
      succeeded           failed
```

Valid transitions are enforced by `Payment.state_changeset/3` and the
`@allowed_transitions` map. Any code attempting an illegal transition gets
an Ecto changeset error, not a silent write.

---

## Retry and failure handling

### Provider timeouts and the MTN-down scenario

This is the most important failure mode for a West African PSP. MTN MoMo (the
dominant payment rail) periodically experiences network degradation — maintenance
windows, high load at peak hours, system incidents. When this happens:

1. Core sends HTTP POST to MTN's API. MTN accepts the request (HTTP 202) and
   sends the customer a USSD prompt.
2. The customer approves the USSD prompt, but MTN's system fails to process
   the confirmation or fails to call back Yagye.
3. Core's HTTP request times out after 30 seconds.
4. The `error_class` is `indeterminate` — we don't know if the charge was applied.

**The resolution chain:**

```
Timeout detected
  payment_attempt.state = 'resolution_pending'
  payment_attempt.idempotency_token = "tok_abc"  ← OUR token sent TO MTN
  ReconciliationWorker scheduled for +15 minutes
      │
      ▼
ReconciliationWorker: query MTN GET /v1_0/requesttopay/tok_abc
  A. MTN: SUCCESSFUL → write ledger, mark succeeded (late booking)
  B. MTN: FAILED     → mark failed, safe to tell merchant
  C. MTN: 404        → charge never applied, mark timed_out
  D. MTN: 503        → reschedule +30 min, +2h, +8h, +24h...
  E. No response after 7 days → mark abandoned, ops alert
```

The `payment_attempts.idempotency_token` is the token Core generated and sent
to MTN as `X-Reference-Id` in the original charge request. It uniquely identifies
the charge so MTN can look it up regardless of their internal state. Without this
token, a post-timeout query to MTN would be impossible — amount + MSISDN alone
are not unique enough.

Oban retry backoff for `PaymentDispatchWorker`: default `attempt^4 + 15` seconds.
Each retry creates a **new** `payment_attempts` row — the attempt history is preserved.

### Hard provider failures

Failures with a `final: true` error code (e.g. `invalid_account`, `blocked`,
`insufficient_funds`) do not retry. The `error_class` is `definite_failure` and
the payment transitions directly to `failed`.

### Circuit breaker protection

After 5 consecutive `indeterminate` outcomes from the same provider in a
15-minute window, Core's circuit breaker opens for that provider. New payments
skip the degraded provider and route to the next eligible rule. The circuit
enters `half-open` after 5 minutes and probes one payment through. See
`docs/architecture/engineering-concepts.md` §26 for the full circuit breaker discussion.

### Idempotency on retry

Each `PaymentDispatchWorker` execution checks whether a submitted attempt
already exists for this payment before calling the provider. If found, it skips
the provider call and processes the existing attempt's result. This prevents
double-charging on Oban retries.

---

## Ledger entries produced by a successful payment

Every successful payment produces two atomic double-entry pairs (plus an optional rolling reserve pair if configured for the merchant). The double-entry invariant (`SUM(debits) == SUM(credits)`) is enforced by `Ledger.post_double_entry/1` and a `DEFERRABLE INITIALLY DEFERRED` PostgreSQL constraint trigger.

**When `credential_source = 'platform'` (Yagye holds the PSP account — Model A):**

1. **`payment_received`** (`source_type: "payment"`):
   - **DR** `settlement_pending` (`amount`) — funds confirmed by PSP awaiting settlement sweep.
   - **CR** `merchant_payable` (`amount`) — gross payment credited to the merchant's payable balance.
2. **`fee_charged`** (`source_type: "fee_record"`, `fee_kind: "psp_margin"`):
   - **DR** `merchant_payable` (`fee_amount`) — platform fee deducted from the merchant's payable balance.
   - **CR** `processing_revenue` (`fee_amount`) — Yagye earns the platform processing fee.
3. **`reserve_hold`** (optional, `source_type: "reserve_hold"`):
   - **DR** `reserve_recovery` (`reserve_amount`)
   - **CR** `merchant_reserve` (`reserve_amount`)

**When `credential_source = 'merchant'` (merchant's own PSP account — Model B):**

Entries 1 and 3 are **skipped** — the PSP settles directly to the merchant's bank;
Yagye never holds these funds and has no settlement obligation.

2. **`fee_charged`** (`source_type: "fee_record"`, `fee_kind: "orchestration_fee"`):
   - **DR** `merchant_payable` (`fee_amount`) — orchestration fee charged.
   - **CR** `processing_revenue` (`fee_amount`) — Yagye earns orchestration revenue.

If the payment is later refunded (`Disputes.create_refund/2` or `Disputes.approve_refund/3`), `Ledger.post_refund/2` reverses the principal (`DR merchant_payable`, `CR settlement_pending`) and `Ledger.post_fee_reversal/2` reverses the proportional fee (`DR processing_revenue`, `CR merchant_payable`).

---

## Platform vs merchant PSP credentials (`credential_source`)

Yagye operates in two distinct modes depending on **whose PSP account was used to
process a payment**. The `payment_attempts.credential_source` field captures this
at dispatch time and drives settlement and fee logic downstream.

### Model A — Platform credentials (`credential_source = 'platform'`)

Yagye holds its own account with the external PSP (`provider_credentials.merchant_id IS NULL`).

```
Customer pays
    → Yagye's Paystack / Stripe / MTN account processes it
    → PSP settles to Yagye's settlement bank account
    → Yagye distributes net to merchant (via payout batch)
```

**Who is responsible for settlement:** Yagye.
**Ledger:** full double-entry (`payment_received` + `fee_charged`) is posted.
**Fee kind:** `psp_margin` — Yagye charges the merchant the spread between what
it pays the PSP and its pricing plan rate.

This applies to **all native rails** (MTN MoMo, AirtelTigo, Telecel) and to any
external PSP where Yagye holds the platform-level account (Paystack for GHS cards,
Stripe for USD cards, etc.).

### Model B — Merchant credentials (`credential_source = 'merchant'`)

An enterprise merchant connects their own PSP account
(`provider_credentials.merchant_id IS NOT NULL`).

```
Customer pays
    → Merchant's own Stripe / Paystack account processes it
    → PSP settles directly to merchant's bank (Yagye not in money flow)
    → Yagye charges orchestration fee only
```

**Who is responsible for settlement:** the merchant's PSP, not Yagye.
**Ledger:** settlement entry is **skipped** — Yagye never held these funds.
**Fee kind:** `orchestration_fee` — Yagye charges for routing + orchestration only.

### Why `provider.kind` is not the right discriminator

`provider.kind == "external_psp"` was the previous check and was wrong. Paystack
is `external_psp` kind even when Yagye holds the platform account. Using kind
would skip the settlement entry for all Paystack payments, including those where
Yagye IS responsible for settlement (Model A). `credential_source`, stamped at
dispatch time from `provider_credentials.merchant_id`, is the correct signal.

### Path to direct rails — GhIPSS and beyond (no code changes needed)

Yagye's goal is regulatory recognition as a PSP in Ghana, which unlocks GhIPSS
membership and direct access to Ghana's national payment infrastructure. This
eliminates the need for Paystack/Stripe as intermediaries for GHS volume:

- **GhIPSS Instant Pay (GIP)** replaces bank-transfer PSPs for real-time credits.
- **NRT (National Redemption Token)** gives Yagye direct card acquiring
  (Visa/Mastercard) — no Paystack needed for GHS cards.
- **GhIPSS ACH** covers batch bank transfers.
- **MoMo interoperability** via GhIPSS means a single connection instead of
  per-operator agreements with MTN, AirtelTigo, and Telecel separately.

**How the routing engine handles the transition — no code changes needed:**

1. Add a new provider row (`kind: "direct_acquirer"`) in the DB.
2. Store Yagye's GhIPSS/acquiring credentials with `merchant_id: nil` (platform-level).
3. Set a higher routing priority than Paystack/Stripe for the relevant methods.
4. Volume shifts automatically — `credential_source` remains `'platform'` and the
   full settlement and ledger logic is identical to today's Model A flows.

---

## Settlement flow (downstream of payment success)

Settlements run periodically (daily by default). The settlement batch job:

1. Selects all `succeeded` payments not yet included in a settlement.
2. Groups by `(merchant_id, provider_id, currency, mode)`.
3. Creates a `settlement_batches` row and `settlements` rows (one per provider
   statement expected).
4. Transitions payments to `in_settlement`.
5. When the provider sends their settlement report (via webhook or file),
   `Settlement.receive_provider_report/2` records the reported amounts and
   runs `run_matching/1` — computes variance and transitions to `matched` or
   `mismatched`.

Mismatched settlements surface in the ops portal for manual review. See
`docs/runbooks/common-incidents.md` → settlement mismatch.

---

## What is not covered here

- **Invoice payments** — an invoice can be paid by a customer via a payment link
  (P16). The payment flow is identical; an additional step links the payment to
  the invoice and transitions it to `paid`.
- **Dispute / refund flow** — disputes are raised against a succeeded payment;
  refunds are provider credit-pushes that reverse the original ledger postings.

---

## Payout / Disbursement flow

Payouts cover two cases driven by the same `PayoutSagaWorker`:

| Case | Trigger | Target |
|---|---|---|
| Settlement payout | `BankDispatchWorker` after a settlement sweep | Merchant's registered MoMo number or bank account |
| Merchant-initiated disbursement | `POST /v1/payouts` by merchant | A `PayoutRecipient` (sub-party); `is_disbursement: true` |

```
PayoutSagaWorker (Oban, queue: :payouts, max_attempts: 5)
    │
    ▼
advance/1 — state machine transitions:

  scheduled
      │  load_payout_target — resolve destination or recipient
      ▼
  validating
      │  check_merchant_balance — merchant_payable >= payout.amount
      ├─ insufficient → awaiting_funds (re-enqueued by PayoutFundsScanWorker after next sweep)
      ▼
  reserving
      │  Ledger.post_payout_committed — DR merchant_payable / CR payout_transit
      ▼
  submitted
      │
      ├─ [simulation mode]
      │   SimulatorAdapter.disburse → {:ok, ref}
      │   Payouts.mark_paid(payout, ref)
      │   → state: paid, provider_reference set, outbox: payout.paid event
      │
      └─ [sandbox / live mode — MTN MoMo mobile_money]
          MTNMomoAdapter.disburse → POST /disbursement/v1_0/transfer
          A. {:ok, ref}      → Payouts.mark_paid immediately (synchronous success)
          B. {:pending, ref} → store provider_reference, stay submitted;
                               await MTN webhook PUT callback or poll via
                               MTNMomoAdapter.get_transfer_status/2
          C. {:error, _}     → Oban retries (up to max_attempts)

  paid / failed — terminal states
```

**Key invariant:** `provider_reference` on the payout is the uuid4 `X-Reference-Id`
sent to MTN — the same value that `MTNMomoAdapter.get_transfer_status/2` and
`referenceIdToRefund` both expect. This is preserved because `disburse/2` stores
`reference_id` (not `externalId`) as `provider_reference`.

**MTN refund flow** (customer payment reversal, distinct from settlement payouts):

```
Disputes.create_refund/2
    │
    ▼
MTNMomoAdapter.refund(attempt, amount_minor, credential)
    │  POST /disbursement/v2_0/refund
    │  referenceIdToRefund = attempt.provider_reference
    │    (the uuid4 X-Reference-Id from the original Collections RequestToPay)
    ▼
{:pending, %{provider_reference: refund_ref}}
    │
    ▼
Poll: MTNMomoAdapter.get_refund_status(refund_ref, credential)
    │  GET /disbursement/v1_0/refund/:ref
    ▼
{:ok, %{financial_transaction_id: id}} → mark refund succeeded, reverse ledger
```

**Credential structure for disbursements** (stored in Floci/AWS Secrets Manager
under `yagye/{env}/providers/mtn_momo_gh/sandbox` or `.../live`):

```json
{
  "subscription_key":              "...",   // Collections
  "disbursement_subscription_key": "...",   // Disbursements — separate product key
  "api_user_id":                   "...",   // shared between both products in sandbox
  "api_key":                       "...",
  "target_environment":            "sandbox" | "production"
}
```

The adapter falls back to `subscription_key` when `disbursement_subscription_key`
is absent, but the Disbursements product rejects the Collections key with 401 —
always set both.
