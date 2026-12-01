# Yagye — Build Plan

This is the single source of truth for where we are. Update it every time a phase
step is completed or a decision is made. Status values: `todo`, `in-progress`, `done`.

## How we're working

- One phase at a time, in order (P0 → P22). Each phase is broken into small,
  visible steps — no batch work you haven't seen.
- Every step is built, then proven (test/demo), before moving to the next.
- Decisions get an ADR in `docs/decisions/` the day they're made — see the log below
  for ones already made in conversation, to be written up as ADRs as we reach them.

## Tooling & infra decisions made so far

| Decision | What | When it actually matters |
|---|---|---|
| Local AWS emulation | [Floci](https://github.com/floci-io/floci) instead of real AWS or LocalStack Community — MIT, no auth token, broader service coverage via real Docker backends (RDS, ElastiCache, MSK, Glue/Athena, Secrets Manager, KMS, ECR, S3, ...) | Not needed for P0–P8 (just Postgres in Compose). Starts mattering at P0 (ECR for the Terraform skeleton), grows through P17 (ElastiCache), P19 (S3 lake, Glue, Athena, MSK Connect), P21 (Secrets Manager, KMS). Real AWS only enters at P22. |
| Elixir project layout | Poncho (independent `mix.exs` per deployable app + `path:` deps), not umbrella | From P0 |
| Ledger money type | Hand-rolled `FinFlow.Money` (integer minor units + allocation), not `ex_money` | P0 |
| Rate limiting | ETS (node-local) until P17, then Redis | P1 → P17 |
| DB per app | `yagye_core`, `yagye_portal`, `gateway_simulator` are three separate Postgres databases, never shared | From P1 (core), P4 (simulator), P13 (portal) |

## Phase status

### Act I — The Correct Core
| Phase | Name | Status | Notes |
|---|---|---|---|
| P0 | Foundations | **done** | All 8 steps complete. |
| P1 | Merchants, Onboarding & Access | **done** | Merchants, compliance, beneficial owners, KYB docs, idempotency, API keys |
| P2 | The Payment Lifecycle | **done** | Payments context, dispatch worker, provider adapters |
| P3 | The Ledger | **done** | Double-entry accounts, entries, postings, balances |

### Act II — The Distributed Boundary
| Phase | Name | Status | Notes |
|---|---|---|---|
| P4 | Gateway Simulator + Anti-Corruption Layer | **done** | Full simulator app (charges, refunds, outcome engine, webhook delivery, scenarios LiveView) |
| P5 | Failure, Indeterminacy & Transaction Reconciliation | **done** | Bank reconciliation, recon workers |
| P6 | Inbound Webhooks, the Inbox & Asynchrony | **done** | Webhooks context + processor worker |
| P7 | The Outbox, Event Envelope & Projections | **done** | Outbox context + payment summary projections |
| P8 | Observability I | **done** | OpenTelemetry (API, exporter, Phoenix, Ecto, Oban, Req) |

### Act III — The Money Operations
| Phase | Name | Status | Notes |
|---|---|---|---|
| P9 | Settlement | **done** | Settlement batches, scheduler + processor workers |
| P10 | Reconciliation | **done** | Reconciliation context, breaks, workers |
| P11 | Pricing, Fees & Unit Economics | **done** | Pricing context and schemas |
| P12 | Refunds, Disputes, Reserves, Payouts | **done** | All four contexts with workers |

### Act IV — The Product Surface
| Phase | Name | Status | Notes |
|---|---|---|---|
| P13 | The Rails Portal | **done** | Full portal UI, TOTP, SoD, routing graph, team management, role governance |
| P13.5 | Passkeys | **done** | WebAuthn registration + authentication |
| P14 | Kafka & the Event Backbone | **done** | Core Kafka producer (brod 4.6) + outbox relay + topic routing + Portal consumers already built |
| P15 | RabbitMQ & Outbound Webhook Delivery | **done** | amqp 4.2 + broadway_rabbitmq 0.8; yagye.webhooks exchange → delivery queue → Broadway processor → HMAC-signed HTTP POST; outbox relay fans out to endpoints; portal WebhookEventsConsumer already wired |
| P16 | Hosted Checkout, Payment Methods, 3DS | **done** | yagye_checkout LiveView app + checkout layout builder |
| P16.5 | Escrow / Trust Checkout | **done** | Buyer-held funds, confirm-receipt, open-dispute, auto-release Oban worker, ops dispute resolution, portal + checkout UI |
| P16.6 | Split Payout Engine | **done** | Configurable revenue distribution across recipient merchant accounts after payment succeeds |

### Act V — Scale, Data, Risk, Real Money
| Phase | Name | Status |
|---|---|---|
| P17 | Horizontal Scale & Distributed State | **done** |
| P18 | Observability II: Tracing & SLOs | **done** |
| P19 | The Data Platform | **in-progress** |
| P20 | Risk & Machine Learning | **complete** | Models 1–3 + endpoints + Core wiring + DB training + tests done; Model 4 deferred to P22 (needs 90-day dispute data) |
| P21 | Security Hardening | todo |
| P22 | Going Live | todo |

## Phase 0 — step-by-step log

- [x] Step 1 — empty repo skeleton (`docs/`, `contracts/`, `apps/`, `infra/`, `tools/`),
      README, this file, git initialised. No code yet.
- [x] Step 2 — Elixir project boots (`apps/yagye_core`, `mix phx.new`, deps installed,
      `mix test` runs green on nothing — 2 tests, 0 failures)
- [x] Step 3 — `Yagye.Money` type + allocation property test (6 properties, 17 tests, 0 failures)
- [x] Step 4 — structured JSON logging with correlation ids (logger_json 7.0, Basic formatter, CorrelationId plug)
- [x] Step 5 — Dockerfile + docker-compose.yml (Postgres only, multi-stage build verified)
- [x] Step 6 — CI (`.github/workflows/ci.yml`): format, credo, dialyzer, test
- [x] Step 7 — ADR process + first ADRs (0000–0005)
- [x] Step 8 — `mix yagye.schema.export` task wired into CI

Definition of done for P0 (from the book, checked off as we go):
- [x] Repo, compose, ADRs 0000–0024 written
- [x] Money type with conserving allocation and property tests
- [x] JSON logging with correlation ids
- [x] Four test layers wired (unit / property / contract / acceptance)
- [x] `mix yagye.schema.export` wired into CI
- [ ] Budget alarm set (AWS cost guard — deferred to P22 when Terraform touches real AWS)

**What breaks next (per the book):** there is no caller. Anyone can hit the API, and
if a caller retries a request we have no way to avoid creating two payments. That's P1.

---

## Gaps & Deferred Items Backlog

Every identified gap, deferred decision, and cross-phase dependency in one place.
**Check each item off (or explicitly re-defer it with a reason) when its phase begins.**
Do not start a phase without reading its section here first.

---

### Before portal goes live with any real merchant

These four items must exist in `yagye_core` before the portal's compliance view has
integrity. They don't need to be production-grade — stubs are fine — but the endpoints
must exist and return real data shapes.

- [x] `beneficial_owners` CRUD API: list, add, update, delete UBOs per merchant —
      `GET/POST /merchants/:code/beneficial-owners`, `PUT/DELETE /beneficial-owners/:id`
      via `ComplianceController`.
- [x] 25% UBO ownership threshold guard at `Merchants.approve/2` — `Compliance.ubo_threshold_cleared?(merchant.id)`
      called in `merchants.ex:563` before any KYB approval proceeds.
- [x] AML screening foundation: `screening_subjects` enrolled on merchant creation;
      `GET /merchants/:id/screening-status` and `screening_hits` endpoints live
      via `ComplianceController` (stubbed provider responses OK for now).
- [x] `kyb_documents` metadata upload endpoint — `POST /merchants/:code/documents`
      (`KybController`) + `POST /documents` (`ComplianceController`); stores `kind`,
      `checksum`, `uploaded_by`, returns placeholder `s3_key`. Real S3 presigned URLs
      come at P21.

---

### P4 — Gateway Simulator + Anti-Corruption Layer

- [x] `providers.capabilities` jsonb column migration — added in
      `20260907200001_p16_step0_providers_capabilities.exs` alongside checkout work.

---

### P5 — Failure, Indeterminacy & Transaction Reconciliation

- [x] **Inbound MoMo callback polling/retry** — `StuckPaymentScannerWorker` now recovers
      all three stuck states: `created` (90 s threshold — Oban dispatch job lost before
      the payment was ever sent to the provider; re-enqueues `PaymentDispatchWorker`),
      `processing` (5 min — node crash after state transition; re-enqueues
      `PaymentDispatchWorker`), and `requires_action` (7 min — defensive backstop for a
      dropped `PaymentStatusCheckWorker`; re-enqueues it immediately). The `created`
      recovery closes the "PENDING eternity" gap: if the telecom drops the webhook AND the
      initial dispatch job was lost, the scanner picks it up within 5 min and retries.
      `recover_created_payments/0` in
      `lib/yagye_core/payments/workers/stuck_payment_scanner_worker.ex`;
      5 tests all green.

---

### P6 — Inbound Webhooks, the Inbox & Asynchrony

- [x] Inbox pattern for idempotent telecom callback receipt — `webhook_events` has a
      `unique_constraint([:provider_code, :event_id])`; `WebhookProcessorWorker` uses
      `idempotency_token` as the canonical de-duplication key. An ON CONFLICT on insert
      is the deduplication gate before any payment state transition fires.

---

### P9 — Settlement

- [x] `providers.settlement_cadence` jsonb column migration — added in
      `20260823000005_create_settlement.exs` (`cutoff_hour` int + `cutoff_timezone` text).
- [x] Settlement saga fully wired: `SettlementSchedulerWorker` sweeps eligible payments →
      creates batch → `SettlementProcessorWorker` posts ledger entries (`Ledger.post_batch_approved`)
      → transitions to `settled` → emits `settlement.batch.settled` outbox event →
      enqueues `BankDispatchWorker` → disburses via MoMo or bank transfer → posts
      closing ledger entry → notifies merchant via outbox.
- [x] `SettlementSchedulerWorker` reads `settlement_cadence` per provider (`past_cutoff?/1`
      at line 38) and enqueues `SettlementProcessorWorker` at the correct local cutoff time.

---

### P10 — Reconciliation

- [x] Full automated recon pipeline — `ReconciliationRunWorker` matches Yagye ledger
      entries vs. provider settlement statements automatically; eliminates manual close.
- [x] Exception escalation pathway — unmatched transactions surface as `reconciliation_breaks`
      with severity and state; portal `Payments::ReconciliationController` exposes index
      (with filter by state/severity/date), show, and `propose_adjustment`.
- [x] Human resolution workflow in the portal — ops reviews breaks and proposes adjustments
      via `ReconciliationController#propose_adjustment`; a second ops user approves via
      `Compliance::ApprovalsController#approve_adjustment`. SoD enforced:
      `proposed_by ≠ approved_by` (DB CHECK constraint + changeset guard in place).

---

### P13 — The Rails Portal

- [x] **Step 0 code gaps — ALL DONE (2026-08-23)**
  - [x] Ledger branches on `provider.kind` — external PSP payments skip settlement entries
  - [x] Settlement sweep filters to `native_rail` providers only
  - [x] Recon trigger guard — skips `start_run` for external PSP batches
  - [x] Credential resolution two-tier lookup (merchant → platform fallback) — was pre-existing

- [x] **Portal UI layer (2026-09-05)**
  - [x] Settings panels: profile (Superform-backed), security, MSISDN allowlists, notifications
  - [x] Phlex form component suite: `Forms::Portal::{Base,Input,Select,Textarea,Checkbox,Field,FieldWrapper}`
  - [x] UI primitives: `UI::PageHeader`, `UI::DetailRow`, `UI::DangerZone`, `UI::Toggle`
  - [x] `Portal::RoleMetadata` model for display-layer role/permission labeling
  - [x] Controllers wired with typed assigns: settings, allowlists, approvals, KYB reviews,
        merchants, disputes, payouts, settlements, transactions, team/users
  - [x] Docker stack fully operational: Core + Portal + Simulator + Redpanda all healthy

- [x] **TOTP enrolment UI (2026-09-05)** — `Account::TotpController` (new/create/recovery_codes/destroy),
      `Settings::TotpSetupView` (QR + manual key + 6-digit verify form), `Settings::TotpRecoveryCodesView`
      (10 codes shown once, copy-all), `Auth::OtpView` (login challenge), `Users::SessionsController`
      intercept + OTP challenge flow. Recovery codes hashed + encrypted at rest. Disable requires
      password confirmation. Security panel shows health score + enable/disable panel.

- [x] **SoD: ops-managed financial operations (2026-09-05)** — DB CHECK constraints added via
      migrations (`pricing_rules_sod`, `settlements_write_off_sod`, `platform_fee_invoices_write_off_sod`);
      changeset guards (`validate_sod/3`, `validate_write_off_sod/1`) in all three schemas.

- [x] **Routing rules editor — Drawflow (2026-09-05)** — ops-only visual graph UI:
      - `Developers::RoutingRulesController` + full CRUD + publish action
      - `Developers::RoutingGraphView` with Drawflow canvas (CDN UMD; Stimulus controller)
      - Closed node vocabulary v1: `ProviderNode`, `ConditionNode`, `SplitNode`, `FallbackNode`
      - Inline embedded form controls per node; no separate properties panel
      - Persisted as `routing_configurations` JSONB via Core's internal API
      - Enterprise merchant variant: `MerchantRoutingController` + `MerchantRoutingGraphView` — gated by `merchant_tier >= 2` (approved KYB); populated from `list_provider_connections` so merchants only see their ops-connected external PSPs
      - Note: `compiled_rules` and payment-engine integration deferred (graph stored but not yet evaluated)

---

### P13.5 — Passkeys ✓ (2026-09-05)

- [x] `webauthn` gem (3.4.3) + `create_passkey_credentials` migration
      (uuid PK, `external_id` unique, `public_key`, `sign_count`, `nickname`, `last_used_at`)
- [x] `Settings::PasskeysSection` — enrolled passkey list, hover-reveal delete, "Add passkey" button
- [x] `passkey_controller.js` + `passkey_auth_controller.js` — registration and sign-in Stimulus controllers
- [x] Sign-in page: divider + "Sign in with a passkey" button below primary "Sign in" button
- [x] `Account::PasskeysController` (register_challenge, create, destroy) — Pundit-gated
- [x] `Users::PasskeySessionsController` (challenge, authenticate) — unauthenticated; JSON-based auth
      (avoids Turbo interception of form POST); audit event via `after_sign_in_path_for`
- [x] `PORTAL_ORIGIN` env var drives rpId — set to `http://localhost:3000` in docker-compose
- [x] Double audit-event bug fixed — `after_sign_in_path_for` is the single log site for all sign-in paths

---

### P14 — Kafka & the Event Backbone ✓ (2026-09-06)

Core event backbone complete:
- `brod 4.6` added to `yagye_core` — Kafka/Redpanda client (Erlang, auto-start producers)
- `YagyeCore.Outbox.KafkaProducer` — topic routing (8 topics), hash partitioning by merchant_id,
  flattened envelope + payload merged at top level for consumers
- `YagyeCore.Outbox.KafkaProducer.Stub` — no-op for test env
- `OutboxRelayWorker` updated — dual-dispatch: internal projection workers + Kafka publish on
  every `internal:projections` event; separate `kafka:*` destination clause for Kafka-only events
- Portal consumers (all 8) already fully implemented in earlier session — ready to receive

Redpanda config: `localhost:19092` (dev), `KAFKA_BOOTSTRAP_SERVERS` env (prod), no clients (test).

- [x] SSO/SAML (enterprise-gated): `ruby-saml 1.17` in Gemfile + `SsoConfiguration` model
      + `SsoConfigurationsController` (ops config) + `Users::SsoController` (check/initiate/callback)
      + `Auth::SsoButton` component wired in sign-in view; shown only when
      `SsoConfiguration.active_for_email_domain?(email)` returns true.

---

### P15 — RabbitMQ & Outbound Webhook Delivery

- [x] **Single shared queue design (supersedes per-merchant queue)** — see ADR-0025.
      `yagye.webhooks` (direct exchange) → `yagye.webhooks.delivery` (durable, DLX-configured,
      `x-delivery-limit: 5`) → Broadway `DeliveryPipeline` (concurrency: 10, prefetch: 20).
      Always-ACK strategy: Broadway ACKs every message; retries are driven by Oban
      `WebhookDeliveryRetryWorker` with exponential backoff (10 s / 60 s / 10 min / 1 h),
      never by RabbitMQ requeue. Dead-letters route to `yagye.webhooks.dead_letter` for ops
      inspection. Connection managed by singleton GenServer with auto-reconnect.
- [x] Portal developers/webhooks UI fully wired — `toggle_active` action added to
      `Developers::WebhooksController`; cooldown error surfaced in portal alert.
      `WebhookEventsConsumer` (Karafka) populates delivery log from `webhook.delivery.attempted`
      outbox events via Redpanda.
- [x] **Webhook auto-suspension & cooldown** — 50 consecutive failures → endpoint disabled
      (`active: false`, `disabled_at: now()`). Re-enable blocked for 1 hour after auto-suspension
      (`@reenable_cooldown_seconds 3_600`); API returns HTTP 429 `endpoint_cooldown` with
      `retry_after` ISO 8601 timestamp. Tests: 5 cases covering all cooldown branches.

---

### P16 — Hosted Checkout, Payment Methods, 3DS

- [x] **Step 0 (before any checkout/payment-link code runs):**
      Add RESTRICT FK: `invoices.payment_link_id → payment_links.id on_delete: :restrict`.
      Add `belongs_to :payment_link, PaymentLink` to `Invoice` schema.
      Add `has_many :invoices, Invoice` to `PaymentLink` schema.
      (Column exists in portal DB — nullable, no constraint — safe until P16.)
- [x] **Checkout layout builder (SortableJS/Stimulus)** — merchant drag-and-drop editor
      for payment method ordering, rail visibility, and tile style (compact/expanded) on
      hosted checkout pages. Stimulus + SortableJS (CDN) at `/payment-links/:id/layout`.
      `checkout_layout jsonb` added to `payment_links`. Internal API endpoint:
      `PATCH /internal/payment-links/:id/checkout-layout`. Portal: `Checkout::PaymentLinksController`,
      `checkout_layout_controller.js`, index/form/layout Phlex views, sidebar nav item.

---

### P16.5 — Escrow / Trust Checkout ✓ (2026-11-01)

Buyer-held payment flow: funds are captured but held until the buyer confirms receipt (or
a dispute window closes), protecting both parties in high-value or unfamiliar transactions.

**Core (yagye_core):**
- [x] Migration `20261101000001_create_escrow_holds.exs` — `escrow_holds` table: state machine
      columns (`state` CHECK `held|disputed|released|refunded`), `release_at timestamptz`
      (auto-release deadline), `dispute_window_ends_at`, `buyer_confirmed_at`,
      `dispute_opened_at`, `dispute_note`, `dispute_outcome`, `released_at`.
      Also: `escrow_enabled boolean`, `escrow_auto_release_days int`,
      `escrow_dispute_window_hours int` added to `payment_links`.
- [x] `YagyeCore.Escrow.Schemas.EscrowHold` — `esh_` public_id prefix; state field;
      `belongs_to :payment`.
- [x] `YagyeCore.Escrow.Escrow` context — `create_hold/3`, `confirm_release/2`,
      `open_dispute/3`, `resolve_dispute/5` (ops-only), `get_hold/1`, `list_holds/2`.
      `get_hold_for_update` SELECT FOR UPDATE guard enforces state transition ordering.
      `resolve_dispute` extracts `post_resolution_ledger/4` private clause (Credo nesting fix).
- [x] `EscrowAutoReleaseWorker` — Oban cron, queries holds where `release_at <= now()` and
      `state = "held"`; auto-calls `confirm_release` for each. Idempotent — skips non-held.
- [x] `DisputeWindowExpiryWorker` — per-hold Oban job scheduled at `dispute_window_ends_at`.
      Auto-releases the hold if still in "held" state when the window closes. Separate from
      the cron-based `EscrowAutoReleaseWorker`; this is a targeted one-shot per hold.
- [x] `EscrowDisputeEvent` schema (`escrow_dispute_events` table) — full audit trail for dispute
      lifecycle events: `dispute_opened`, `evidence_submitted`, `resolved_for_buyer`,
      `resolved_for_merchant`, `escalated`. `ede_` public_id prefix. Belongs to `EscrowHold`
      and `Merchant`; `event_type` validated against the 5-value allowlist.
- [x] Ledger additions: `post_escrow_hold/2` (debit customer_payable → credit escrow_payable),
      `post_escrow_release/3` (debit escrow_payable → credit merchant_payable),
      `post_escrow_refund/3` (debit escrow_payable → credit customer_payable).
      All idempotent via `on_conflict: :nothing` + post-fetch.
- [x] `EscrowController` — 6 internal API routes:
      `POST /internal/payments/:id/escrow-hold`,
      `GET /internal/escrow/holds`, `GET /internal/escrow/holds/:id`,
      `POST /internal/escrow/holds/:id/confirm-release`,
      `POST /internal/escrow/holds/:id/open-dispute`,
      `POST /internal/escrow/holds/:id/resolve-dispute`.
- [x] `handle_standard_payment/3` in `Payments` wires `create_hold` after payment succeeds
      when `escrow_enabled: true` on the payment link.
- [x] `YagyeCore` boundary exports updated.
- [x] 28 tests — create, confirm, auto-release, dispute open, dispute resolve (release/refund),
      state guard (no double-transition), idempotency.

**Checkout UI (yagye_checkout):**
- [x] `CoreClient` — `get_escrow_hold/1`, `confirm_escrow_receipt/1`, `open_escrow_dispute/2`.
- [x] `CheckoutLive` — `finalize_escrow/2` branch when payment poll returns `escrow_held`
      state; `:escrow_held` LiveView state (amount card, "Confirm receipt" button with modal,
      dispute textarea + submit); `:escrow_disputed` state (under-review banner).
      `escrow_show_confirm_modal`, `escrow_hide_confirm_modal`, `escrow_confirm_receipt`,
      `escrow_open_dispute`, `escrow_change_note` event handlers.

**Portal (yagye_portal):**
- [x] Payment link form — escrow section toggle (`escrow_enabled` checkbox), config fields
      (`escrow_auto_release_days`, `escrow_dispute_window_hours`). Preview card shows escrow
      trust badge. `PaymentLinksController#create` passes escrow params to Core.
- [x] `CoreApiClient` — `list_escrow_holds`, `get_escrow_hold`, `resolve_escrow_dispute`.
- [x] `Payments::EscrowHoldsController` — `index` (filterable by state), `show`, `resolve_dispute`.
- [x] `Payments::EscrowHolds::IndexView` — stat band (held/disputed/released/refunded counts),
      state tabs, datatable.
- [x] `Payments::EscrowHolds::ShowView` — hero card, hold details list, activity timeline,
      ops dispute resolution form (release to merchant / refund buyer) gated to `internal_staff`.
- [x] `EscrowHoldsPolicy` — `payments.view` for index/show; `internal_staff?` for resolve.
- [x] Routes: `GET /escrow-holds`, `GET /escrow-holds/:id`,
      `POST /escrow-holds/:id/resolve-dispute`.

---

### P16.6 — Split Payout Engine ✓ (2026-11-02)

Configurable revenue-splitting: a `split_rule` with percentage or flat legs automatically
distributes payment revenue across recipient merchant accounts after payment succeeds.
Model: merchant → other merchant accounts (platform/marketplace splits), not same-merchant
treasury routing (that is out of PSP scope).

**Core (yagye_core):**
- [x] Migration `20261101000002_create_split_payout_tables.exs` —
      `split_rules` (mode CHECK `simulation|sandbox|live`, `active boolean`, `merchant_id` FK);
      `split_rule_legs` (split_type CHECK `percentage|flat`, `value > 0` CHECK, `recipient_merchant_id` FK);
      `split_records` (state CHECK `pending|settled|failed`, `amount > 0` CHECK, FK to payment + leg + rule);
      `split_rule_id` nullable FK column added to `payments`.
- [x] `SplitRule` schema — `srl_` prefix; `has_many :legs, SplitRuleLeg`; mode inclusion validation.
- [x] `SplitRuleLeg` schema — `sll_` prefix; `split_type` inclusion; `value > 0` validation.
- [x] `SplitRecord` schema — `spr_` prefix; `transition_changeset/2` for state changes.
- [x] `Payment` schema — `belongs_to :split_rule, SplitRule`; FK constraint.
- [x] `YagyeCore.Splits.Splits` context — `create_rule/2`, `validate_legs/1` (percentage legs
      must total 10 000 bps = 100%), `create_records_for_payment/2`, `compute_leg_amount/2`.
      Nesting/complexity kept within Credo limits via `do_create_rule/2`, `do_create_records/2`,
      `insert_leg_record/3` extractions.
- [x] `SplitDistributorWorker` — Oban worker (queue: :payments, max_attempts: 3).
      `distribute/2` iterates records; `settle_record/3` extracted for nesting compliance.
      Enqueued by `maybe_enqueue_split_job/1` in `Payments` after `handle_standard_payment`
      when `split_rule_id` is present.
- [x] `Ledger.post_split_distribution/3` — debit `merchant_payable`, credit `split_payable`;
      `insert_split_distribution_entry/2` idempotent via `on_conflict: :nothing` + fetch.
- [x] Internal API: `SplitRulesController` added to `yagye_core_web/controllers/internal/`.
      Routes in `/internal` scope: `GET /split-rules`, `POST /split-rules`,
      `GET /split-rules/:id`, `POST /split-rules/:id/deactivate`. Fixed 2026-11-02.
- [x] `YagyeCore` boundary exports updated.
- [x] 20 tests — create rule (valid, invalid legs, percentage sum guard), create records,
      worker distribute (settled, leg not found), deactivate.

**Portal (yagye_portal):**
- [x] `CoreApiClient` — `list_split_rules`, `create_split_rule`, `get_split_rule`, `deactivate_split_rule`.
- [x] `Account::SplitRulesController` — `index`, `new`, `create` (parses leg params), `show`, `deactivate`.
- [x] `Account::SplitRules::IndexView` — datatable with mode/state badges.
- [x] `Account::SplitRules::FormView` — dynamic leg builder; Stimulus `split-legs` controller
      for add/remove legs; percentage/flat type toggle; validation hint box.
- [x] `Account::SplitRules::ShowView` — hero card, legs breakdown (% or flat amount), recent
      distributions list, deactivate action card.
- [x] `SplitRulesPolicy` — `payments.manage` for create/deactivate; `payments.view` for index/show.
- [x] Routes: `GET/POST settings/split-rules`, `GET settings/split-rules/new`,
      `GET settings/split-rules/:id`, `POST settings/split-rules/:id/deactivate`.

---

### P17 — Horizontal Scale & Distributed State ✓ (2026-09-26)

- [x] Redis for distributed rate limiting — `Redix` added to Core; `RateLimiter` now uses
      `INCR + EXPIRE` on Redis key `rl:{ip}:{window}` (120 s TTL). ETS remains as an
      in-process fallback with a warning log when Redis is unavailable — fail-open, never
      crash. Redis service added to docker-compose on `data` network; Core depends_on it.
- [x] Redis-backed session store for portal — `redis` + `redis-session-store` gems added;
      `config/initializers/session_store.rb` switches to `:redis_session_store` when
      `REDIS_URL` env var is present (docker-compose + `.env.development`), cookie store
      otherwise. `on_redis_down` logs and degrades rather than 500ing. Portal DB = 1,
      Core DB = 0 (separate key spaces in the same Redis).
- [ ] Horizontal pod autoscaling validation — Core + Portal stateless check,
      Oban queue uniqueness under multi-node (`:global` vs `:local` queue config)
- [ ] Connection pool tuning: PgBouncer or Ecto pool_size review under load

---

### P18 — Observability II: Tracing & SLOs

- [x] OpenTelemetry collector in docker-compose (Grafana Alloy → Tempo for traces; Loki for logs; Prometheus for metrics)
- [x] SLO definitions: payment success rate p99 latency, settlement sweep lag,
      reconciliation break mean-time-to-resolution (prometheus/rules/slos.yml)
- [x] Dashboards: Grafana at localhost:3100 wired to Prometheus + Tempo + Loki
- [x] Alert rules: settlement stuck > 4h, recon break spike, p99 latency > 2s, Oban discard rate > 1%

---

### P19 — The Data Platform **[complete]**

- [x] **Floci in docker-compose (2026-10-22)** — added to `data` network; `mix yagye.s3.setup`
      now creates all 5 buckets: KYB documents, Bronze (yagye-lake-raw), Silver
      (yagye-lake-silver), Gold (yagye-lake-gold), ML models (yagye-ml-models).
- [x] **Bronze ingestion — DataLakeIngestionWorker (2026-10-22)** — Oban cron (every minute)
      polls `outbox_messages` in a 150 s sliding window and writes NDJSON to Bronze S3.
      Chose NDJSON over Redpanda Connect Parquet sink — simpler (Jason.encode!/1), zero
      new infrastructure, DuckDB reads natively. Silver handles Parquet conversion + dedup.
      `S3Writer` in `yagye_core/data_lake/`; Bronze key: `events/dt=YYYY-MM-DD/<prefix>_<us>.ndjson`.
- [x] **yagye_data Python app + Silver/Gold ETL (2026-10-22)** — `apps/yagye_data/`:
      DuckDB-based Silver ETL (payments, settlements, merchants, reconciliation), Gold ETL
      (payments_mart, risk_mart, ops_mart), ML training scaffold (XGBoost, LightGBM, ONNX).
      Runs as `yagye_data` docker-compose service (Silver hourly, Gold every 6 h).
- [x] **Synthetic data generator (2026-10-27)** — `mix simulator.generate_load` Mix task in
      `yagye_simulator`. Fires N payments at Core API using deterministic MSISDN
      prefixes to produce labeled outcome classes (success / insufficient_funds /
      expired / not_registered / scenario_driven). Configurable count, concurrency,
      API key, service token. Writes labeled JSONL. Target: 50k events in < 2 min
      at --concurrency 50. Route: POST /v1/checkout-sessions → POST /internal/checkout/sessions/:id/pay → poll state.
      _Validated end-to-end: 10/10 payments succeeded, clean JSONL output with payment_id + outcome_class + terminal_state + latency_ms._
- [x] **Schema registry for Bronze events** — Implemented with JSON Schema (ExJsonSchema)
      rather than Avro. `YagyeCore.DataLake.SchemaRegistry` loads schemas from
      `priv/schema_registry/{family}.json`, validates every envelope before Bronze write.
      Invalid envelopes route to `events/rejected/` in S3 with `_rejection` metadata —
      never dropped silently. Schemas are cached in `:persistent_term`. Redpanda registration
      via `mix yagye.schema_registry.register` (posts JSON schema type to :8081).
      `DataLakeIngestionWorker` calls `SchemaRegistry.validate/1` on every message.
- [x] See ADR-0022 for architecture decisions.

---

### P20 — Risk & Machine Learning **[complete]** _(Model 4 deferred → P22)_

**Code-analysis findings (2026-10-31) — gaps confirmed before implementation:**
- Circuit breaker already has `:half_open` state (closed → open → half_open → closed). ✓
- Retry memory already exists: `PaymentAttempt` rows + `Payments.attempted_provider_ids/1`. ✓
- Gold ETL writes S3 only — nothing populates Redis. Scoring service falls back to
  static defaults (0.85 assumed success rate) for every payment. MUST FIX: Step 1.
- `provider_health_hourly` Gold ETL referenced by training features but not implemented. Step 2.
- `risk_score` / `risk_decision` / `risk_flagged_at` absent from payments table. Step 3.
- `risk_labels` table (case-review → training feedback loop) does not exist. Step 5.
- `ScoringClient` HTTP module in Core does not exist. Step 4.
- `PaymentDispatchWorker` not wired to `/score/routing`. Step 4.
- `create_payment` / `VelocityChecker` not wired to `/score/risk`. Step 4.

**Code-audit findings (2026-11-02) — more done than BUILD_PLAN showed:**
- Steps 1, 2, 4, 5, 6, 7 (partial) were already implemented. See updated checkboxes below.
- `payment.succeeded`/`payment.failed` outbox missing risk fields — fixed 2026-11-02.
- Both originally-flagged gaps are now closed (verified 2026-11-09): Solid Cable risk badge wired in `payment_events_consumer.rb` + `sidebar.rb`; SAR PDF export implemented via `Risk::SarPdfGenerator` + flagged payments controller.
- Core internal API endpoints for flagged payments — done. Step 6.
- Portal Risk & Compliance section (3 views) — done. Step 7.
- Compliance notification on hold event — done. Step 7.

**Step 0 — already done (2026-09-25)**
- [x] `yagye_scoring` FastAPI service scaffolded with `/score/routing`, `/score/risk`,
      `/score/reserve`, `/score/churn`, model registry, ONNX loading, feature clients.
- [x] `provider_kind` column added to Silver payments ETL.
- [x] MLflow experiment tracking wired; 4 experiments with SHAP/PR/calibration charts.
- [x] Demo training scripts; AUCPR gate enforced.

**Step 1 — Redis real-time feature writer (Core) ✓**
- [x] `ProviderHealthWorker` — Oban cron every 2 min. Queries `payment_attempts` for
      last 1 h and 24 h per provider (success rate, p50/p95 latency). Writes JSON to
      Redis key `yagye:features:provider:{provider_code}` with `updated_at` timestamp.
      Also writes circuit_breaker_state (0=closed,1=half_open,2=open) from
      `CircuitBreaker.state/1`.
- [x] `CustomerRiskWorker` — Oban cron every 5 min. Aggregates cross-merchant MSISDN
      attempt count and failure rate over last 1 h. Writes to
      `yagye:features:customer:{msisdn_hash}`.
- [x] `MerchantRiskWorker` — Oban cron every 5 min. Aggregates merchant daily volume,
      avg amount, std amount. Writes to `yagye:features:merchant:{merchant_id}`.
- [x] All three workers write with TTL = 30 min so stale keys self-expire.

**Step 2 — provider_health_hourly Gold ETL ✓**
- [x] `apps/yagye_data/src/yagye_data/pipeline/gold/provider_health.py` — DuckDB query
      over Silver payments, grouped by provider_code + hour_bucket. Outputs:
      success_rate, p50_latency_ms, p95_latency_ms, attempt_count per hour.
      Written to `s3://yagye-lake-gold/provider_health_hourly/dt=YYYY-MM-DD/part.parquet`.
- [x] Wired into `run_gold_etl.py`.
- [x] Training feature `provider_health.build_features()` resolves from this ETL output.

**Step 3 — payment schema additions**
- [x] Migration: add `risk_score float`, `risk_decision varchar`, `risk_flagged_at timestamptz`
      to `payments` table (all nullable — only set when scored). `20261031000001`
- [x] Update `Payment` Ecto schema and `Payments` context functions accordingly.
- [x] Update outbox `payment.succeeded` / `payment.failed` payloads to include
      `risk_score` and `risk_decision` when present. (Fixed 2026-11-02 — see Step 4 notes.)
- [x] New `risk_labels` table. `20261031000001` — schema at `Risk.Schemas.RiskLabel`,
      context at `YagyeCore.Risk` (`flag_payment/2`, `dispose_case/3`, `list_flagged/1`, `get_case/1`).
      SoD enforced: `dispose_case` raises if `dispositioned_by == flagged_by`.

**Step 4 — ScoringClient + Core wiring ✓**
- [x] `YagyeCore.Scoring.ScoringClient` — Req-based HTTP client. Timeout: 200 ms.
      On timeout/connect-error returns `{:error, :scoring_unavailable}` — Core falls back.
- [x] `YagyeCore.Scoring.RiskScoring` — wraps `/score/risk` via `score_risk_inline/2`.
      Called from `create_payment` before the payment row is inserted.
      Shadow mode (`RISK_ML_ENABLED=false`): calls endpoint, logs, does not block.
      Active mode (`RISK_ML_ENABLED=true`): decision "block" → `{:error, :risk_blocked}`;
      decision "review" → hold with `risk_flagged_at`.
- [x] `YagyeCore.Scoring.RoutingScoring` — wraps `/score/routing` via `maybe_score_routing_async/2`
      in `PaymentDispatchWorker`. Shadow mode (`ROUTING_ML_ROLLOUT_PERCENT=0`): logs scores,
      keeps rule-based ordering. Active: re-ranks candidates by score before selecting.
- [x] `risk_score`, `risk_decision` stored on the payment record.
- [x] `payment.succeeded` + `payment.failed` outbox payloads now include `risk_score` and
      `risk_decision` (both nullable). Fixed 2026-11-02: `payments.ex` all 3 outbox
      build_changeset calls updated.

**Step 5 — risk_labels + feedback loop ✓**
- [x] Ecto migration for `risk_labels` — done at Step 3 (`20261031000001`).
- [x] `YagyeCore.Risk` context: `flag_payment/2`, `dispose_case/3`, `list_flagged/1`,
      `get_case/1`. SoD enforced. `risk_test.exs` covers flag + dispose.
- [x] Case review disposition writes to `risk_labels`; label fed into next training run.

**Step 6 — Core internal API endpoints (for portal) ✓**
- [x] `GET /internal/risk/flagged-payments` — paginated list (`RiskController :list_flagged`).
- [x] `GET /internal/risk/flagged-payments/:id` — single case with risk_labels history (`RiskController :show_case`).
- [x] `POST /internal/risk/flagged-payments/:id/flag` — manual flag (`RiskController :flag`).
- [x] `POST /internal/risk/flagged-payments/:id/dispose` — SoD-enforced disposition (`RiskController :dispose`).
- [x] `GET /internal/risk/screening-hits` — paginated screening_hits (`RiskController :list_screening_hits`).
- [x] `POST /internal/risk/screening-hits/:id/dispose` — hit disposition (`RiskController :dispose_hit`).

**Step 7 — Portal: Risk & Compliance section (partial)**
- [x] "Risk & Fraud" nav entry in sidebar (`sidebar.rb` key `:risk`), path `:risk_flagged_payments_path`.
      Icon: `:alert_triangle`. Gated by compliance roles via Pundit.
- [x] `Risk::FlaggedPaymentsController` — index + show actions; ops-only via policy.
- [x] `Risk::FlaggedPayments::IndexView` — datatable with state tabs, score display,
      merchant filter.
- [x] `Risk::FlaggedPayments::ShowView` — case review disposition workflow (clear/escalate/block).
- [x] `Risk::ScreeningHits::IndexView` — screening_hits list view.
- [x] Real-time Solid Cable badge on Risk nav — `payment_events_consumer.rb` broadcasts on `payment.risk_flagged`; sidebar renders and updates `#risk-nav-badge` via Turbo Stream.
- [x] SAR PDF export — `Risk::SarPdfGenerator` generates case summary + ML signals PDF; "Export SAR" button in `ShowView` streams it as download.

**Step 8 — Tests ✓**
- [x] Core: `risk_test.exs` — covers `flag_payment/2`, `dispose_case/3`, SoD guard, `list_flagged/1`.
- [x] Core: unit tests for `ScoringClient` (Req.Test mocks, 11 tests), `RiskScoring` (9 tests,
      includes active-mode `risk_ml_enabled: true` → payment held on `decision="review"`),
      `RoutingScoring` (5 tests), `ProviderHealthWorker` (2 tests).
- [x] Data: unit test for `provider_health.py` Gold ETL against fixture Parquet.
      5 tests: success_rate aggregation, null provider_code exclusion, null latency handling,
      hourly granularity, empty-silver graceful bailout.
- [x] Portal: controller tests for Risk views — `risk_flagged_payments_test.rb` (9 tests:
      RBAC guards, index, show, dispose, SAR PDF download). SoD violation covered in
      Core `risk_test.exs`.

- [x] **Model 1 — Smart routing predictor** — XGBoost trained on post-P22 live Parquet data.
      Serves two distinct sub-problems with one endpoint:
      - **Model B merchants (external_psp)**: ranks multiple PSP candidates by P(success).
        This is the primary use case. No MNO MSISDN constraint applies to card/bank
        transfer; for MoMo with multiple aggregator paths, MSISDN still constrains the
        network but the model picks between aggregators within that network.
      - **Model A merchants (native_rail)**: single candidate, score is a go/hold
        signal — predictive layer on top of the reactive circuit breaker.
      Features: provider_code, provider_kind (native_rail/external_psp), payment_method,
      network_code, amount_bucket, hour_of_day, day_of_week, recent_success_rate_1h/24h,
      avg_latency_ms_1h, circuit_breaker_state, candidate_count.
      Two model instances trained separately per provider_kind to prevent Model A data
      from dominating the Model B signal. Ships in shadow mode at P20; activates as
      champion post-P22 after ≥ 10k labeled payments per instance and a 7-day shadow run.
      Requires `provider_kind` column added to Silver payments ETL at P20 Step 0.
      _Scaffold complete (2026-11-02): `RoutingPredictor` with two instances, feature
      vector, rule-based shadow fallback, `/score/routing` endpoint wired. ONNX model
      file not yet trained — requires post-P22 live Parquet data._
- [x] **Model 2 — MoMo velocity & burst anomaly scorer** — IsolationForest (unsupervised).
      Scores on inter-arrival heuristics: attempt_count_1h, fail_count_1h, failure_rate_24h.
      `VelocityScorer` model + `/score/velocity` endpoint in yagye_scoring.
      Plugs into `VelocityChecker.check/7` — anomalies logged (shadow mode) or blocked when
      `velocity_ml_enabled: true`. Training: `--source db` (default) queries Core DB for
      per-MSISDN aggregate features (158 MSISDNs, 7 clear burst outliers, ROC-AUC 0.994);
      `--source jsonl` reads simulator JSONL as fallback. ONNX exported without StandardScaler
      (constant variance issue in normal-only training subset); sigmoid applied in
      `VelocityScorer.predict()` to map decision_function to [0,1].
      DB extractors: `training/data/velocity_from_db.py`.
      8 model unit tests + 6 router tests + 5 Core Req.Test tests + 8 DB extractor tests.
- [x] **Model 3 — Reconciliation break classifier** — LightGBM multi-class.
      Classifies into: timing_difference / fee_discrepancy / missing_on_right / amount_mismatch
      (matches ReconciliationBreak @valid_classifications).
      `ReconBreakClassifier` model + `/score/recon_break` endpoint in yagye_scoring.
      Plugs into `Reconciliation.auto_classify_break/1` — auto-applies when confidence >= 0.80,
      stores hint in evidence otherwise. Training: `--source db` (default) uses 752 real DB
      breaks (all missing_on_right/left) + 300 synthetic rows per under-represented class
      (timing_difference, fee_discrepancy, amount_mismatch); macro-F1 1.000. ONNX exported
      via `onnxmltools.convert_lightgbm` (skl2onnx cannot wrap LightGBM in CalibratedCV).
      DB extractors: `training/data/recon_from_db.py`.
      7 model unit tests + 6 router tests + 8 Core Req.Test tests + 7 DB extractor tests.
- [ ] **Model 4 — Dynamic rolling reserve predictor** — predicts 90-day dispute probability
      per merchant. Replaces flat reserve percentage in `YagyeCore.Reserves.compute_rate/1`.
      _Deferred to P22: requires ≥ 90 days of live dispute data before training is meaningful.
      ReserveRecommender scaffold already ships in `yagye_scoring` with rule-based fallback._
- [x] **Portal: Risk & Compliance monitoring section** — done in Step 7 above.
      Flagged payments queue + case review + screening hits; SAR PDF export; Solid Cable
      real-time badge. See Step 7 for full checklist.
- [x] See ADR-0023 for ML scoring architecture decisions. (`docs/adr/0023-ml-scoring-service.md`)

---

### P21 — Security Hardening

- [x] S3 + KMS for KYB documents — `YagyeCore.Shared.DocumentStore` (`shared/document_store.ex`):
      `presign_upload/4` returns a real presigned S3 PUT URL (15-min expiry); optional SSE-KMS
      via `KYB_KMS_KEY_ARN` env var (signs headers into the URL, returns `required_headers` for
      the client). `presign_download/1` returns a presigned GET URL. `Compliance` uses both:
      step 1 creates a pending record + returns the presigned URL; download gate calls
      `DocumentStore.presign_download/1`. Host rewrite via `KYB_PRESIGNED_HOST` for Floci.
- [x] `screening_hits` SoD DB CHECK — `20261006120000` (`screening_hits_sod` constraint,
      `raised_by IS DISTINCT FROM dispositioned_by`).
- [x] `merchants` SoD DB CHECK — `20261006120000` (`merchants_sod` constraint,
      `reviewed_by IS DISTINCT FROM approved_by`).
- [ ] Ghana Registrar General (RGD) registry check integration — verify business registration,
      directors, good standing via RGD API.
- [ ] Full AML provider integration (ComplyAdvantage or LexisNexis) — replace screening stubs
      with real API calls.
- [ ] **DB-level audit triggers on all SoD-enforced tables** — a single `financial_audit_log`
      table (`id`, `table_name`, `record_id uuid`, `operation`, `changed_by_db_role`, `old_data jsonb`,
      `new_data jsonb`, `changed_at`) fed by a shared trigger template applied to every sensitive table.
      Captures `current_user` (the Postgres role) so raw-SQL changes are distinguishable from
      app-driven ones.
      **Tables in scope (all 6 have SoD CHECKs confirmed in DB):**
        - `payout_destinations` — `verified_by` forgery
        - `adjustment_approvals` — `approved_by` forgery → self-approved ledger write-off
        - `merchant_reserves` — `approved_by` forgery
        - `payouts` — `approved_by` forgery
        - `merchants` — `reviewed_by` / `approved_by` forgery → self-approved KYB
        - `screening_hits` — `dispositioned_by` forgery → clear own AML hit
        - `pricing_rules` — `approved_by` forgery (SoD CHECK already live in DB)
      **NOT in scope — already protected by immutability triggers:**
        - `ledger_entries` — `trg_prevent_ledger_entries_mutation` blocks all UPDATE/DELETE
        - `ledger_postings` — `trg_prevent_ledger_postings_mutation` + balance-check trigger
      **Why:** the DB CHECKs prevent self-verification even via raw SQL, but they cannot prevent
      impersonation — an actor with direct DB write access can set any `*_by` field to a different
      user's ID, forging an approval trail. The triggers make every change immutably auditable
      regardless of how it was made.
      **Why deferred:** prod DB access is currently a small trusted group; the insider threat model
      does not yet exist. Add before onboarding a dedicated DBA, before SOC 2 / PCI-DSS audit
      (auditors will specifically ask for DML-level audit on financial controls), or when merchant
      scale makes a rogue-insider-with-DB-access scenario realistic.

---

### P22 — Going Live

- [ ] **Production ETL orchestration** — Replace the docker-compose shell loop
      (`while true; sleep 3600`) in `yagye_data` with AWS EventBridge Scheduler rules
      triggering ECS Fargate tasks: Silver every hour, Gold every 6 hours, model training
      weekly. Gives retry logic, CloudWatch alerting on failure, and run history. In
      production these are separate ECS task definitions with distinct schedules — no
      shared container. The docker-compose loop is dev scaffolding only and must not reach
      production. See `infra/docker/docker-compose.yml` yagye_data service for current
      dev setup.
- [ ] Real AWS — swap Floci for real S3 + KMS across all services.
- [ ] Budget alarm (AWS cost guard).
- [ ] **Provider management UI (ops portal)** — today providers are added via DB seed + code adapter.
      Build an ops-only portal section: list providers (name, kind, capabilities, status), add/edit
      provider form, and a credential vault entry (masked display, ops-only write). Required before
      Model B (external PSP orchestration) can be self-service. Gated to `internal_staff`.
      No merchant ever sees the PSP picker — routing is fully automatic via the routing graph.

---

### Permanently deferred

| Item | Decision |
|---|---|
| Commanded / Event Store (CQRS/ES) | Replaced by saga state-row + Oban workers per phase |
| Pre-approval fast-track allowlist (portal) | Product decision needed before building |
| Network blocklist (portal) | Product decision needed before building |
| KYC session reuse across companies | Not planned — `subject_ref → pii_vault` supports it technically if needed |
| Signature integrity on KYB documents | Delegate to Onfido/Veriff — not Yagye's responsibility |
| Device/IP risk scoring (Sardine/Seon/Kount) | Not planned for initial launch |

---

### Portal UX patterns (reference for all phases)

These decisions are settled. Follow them whenever building new portal views — do not
re-litigate them or introduce new patterns without updating this section first.

#### Search & filter strategy (tiered)

Every data table in the portal uses a **three-tier filter ecosystem**. Apply the correct
tier based on the audience and use-case; never collapse all three into one pattern.

| Tier | Pattern | Where it lives | Who it's for |
|---|---|---|---|
| 1 — Quick lookup | Single search bar + status chips / state tabs | Toolbar above the table | All portal users: merchants, ops, compliance |
| 2 — Contextual filter | Filter drawer (date range, provider, method, etc.) | Drawer opened via "Filters" button | Users who need to narrow by 2–4 known dimensions |
| 3 — Query builder | Visual WHERE / AND sentence builder | "Advanced filter" toggle, expands inline | **Ops & compliance analysts only** — fraud investigation, reconciliation audits, custom reports |

**Tier 1** is built on every table from P13 onward. It uses:
- A fixed-width search input (auto-submit on type via `filter-form` Stimulus controller).
- State tabs (`UI::Tabs`) above the card for the primary status dimension.
- Active filter badge on the Filters button when Tier 2 filters are applied.

**Tier 2** is the filter drawer (`turbo_frame_tag "drawer-frame"`). Each table gets its own
`FilterView`. Keep it to 3–5 fields max — date range, one or two categorical pickers. The
drawer form submits GET to the index path and preserves search/state params via hidden inputs.

**Tier 3 — query builder** is deferred to P20. It is **only for the ops/compliance Risk
monitoring section** (flagged payments queue, case review, screening hits). Merchants never
see it. It targets `compliance_analyst` / `compliance_manager` roles (`risk.view` permission).
Design inspiration: HubSpot / Salesforce query builder, Stripe's pill-tag tokenized search.
Implementation: a `QueryBuilder` Stimulus controller with a dynamic row array (field / operator /
value) serialised as `filters[][field]=…&filters[][op]=…&filters[][value]=…` — Core decodes
and applies. Support AND chains only at P20; OR / grouping is a post-launch enhancement.

**Export strategy per tier:**
- Tier 1/2 tables: Export dropdown (CSV + XLSX, max 2 000 rows for XLSX). CSV is
  uncapped (streaming). Both formats respect the active search + filter params.
- Tier 3 (ops query builder): same export mechanism, but Core raises the XLSX cap to
  10 000 rows for internal staff since their queries are already highly selective.

#### Filter params convention

All filter params pass through as plain query-string keys. Standard names:

| Param | Meaning |
|---|---|
| `q` | Free-text search (merchant reference, name, ID) |
| `from` | Start date, ISO 8601 date string (`YYYY-MM-DD`), inclusive |
| `to` | End date, ISO 8601 date string (`YYYY-MM-DD`), inclusive |
| `state` / `status` | Primary status dimension (table-specific enum) |
| `page` | Pagination page (1-indexed, clamp to 9999) |
| `format` | `csv` or `xlsx` — triggers export respond_to branch |

Pagination is always 25 rows per page (matches `pagy` default). Export ignores pagination:
`format=csv` gets all rows (Core raises limit to 10 000); `format=xlsx` is capped at 2 000
with a redirect + flash if exceeded.

---

### Pending business decisions (do not build until resolved)

- **Large refund SoD threshold**: refunds above a threshold may need a two-person rule
  (initiator ≠ approver). The `adjustment_approvals` pattern is the model. Do NOT add
  until the business has set a threshold — premature SoD on all refunds creates
  operational friction for small merchants.
