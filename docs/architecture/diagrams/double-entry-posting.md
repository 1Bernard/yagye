# Double-Entry Ledger: Posting Flow

Last updated: 2026-11-27

```
DOUBLE-ENTRY LEDGER: POSTING FLOW DIAGRAMS
==========================================
Last updated: 2026-11-27

ACCOUNT TYPES (YagyeCore.Ledger.Account)
────────────────────────────────────────

  settlement_pending      — Funds confirmed by PSP awaiting settlement sweep.
  merchant_payable        — Liability to a specific merchant (net of fees/reserves).
  settlement_approved     — Transit account for an SoD-approved settlement batch
                            awaiting bank wire confirmation.
  processing_revenue      — Yagye's platform fee revenue account.
  payout_transit          — Transit account for an in-flight merchant payout.
  yagye_float             — Yagye's external PSP/bank float position.
  merchant_reserve        — Withheld rolling reserve (risk buffer).
  reserve_recovery        — Offset account for rolling reserve holds/releases.
  escrow_held             — Funds locked during an open chargeback/dispute.
  reconciliation_suspense — Temporary holding for reconciliation breaks.

KEY INVARIANTS:
  1. At every COMMIT, SUM(debits) = SUM(credits) per entry_id
     (enforced by Ledger.post_double_entry/1 + DEFERRABLE DB trigger).
  2. Every entry is idempotent on (source_type, source_id, entry_type);
     retrying an existing entry never duplicates postings or balance updates.
  3. Transit accounts (payout_transit, settlement_approved) must return to 0
     once a flow completes or is reversed. LedgerIntegrityWorker audits all
     4 ledger invariants every 15 minutes.

──────────────────────────────────────────────────────────────────────────────

SCENARIO 1: SUCCESSFUL PAYMENT + PLATFORM FEE + ROLLING RESERVE
  Merchant: Kofi's Shop    Amount: GHS 100.00 (10,000 pesewas)    Fee: 2.50% (250)

STEP 1 — Payment confirmed (Ledger.post_payment_succeeded/1):

  Entry:  payment_received  (source_type: "payment")
  ┌─────────────────────┬───────────┬───────────┐
  │ Account             │ Debit     │ Credit    │
  ├─────────────────────┼───────────┼───────────┤
  │ settlement_pending  │ 10,000    │           │   ← receivable from PSP
  │ merchant_payable    │           │ 10,000    │   ← gross credited to merchant
  └─────────────────────┴───────────┴───────────┘
  Sum: 10,000 = 10,000 ✓

STEP 2 — Platform fee deducted (Ledger.post_fee/2):

  Entry:  fee_charged  (source_type: "fee_record")
  ┌─────────────────────┬───────────┬───────────┐
  │ Account             │ Debit     │ Credit    │
  ├─────────────────────┼───────────┼───────────┤
  │ merchant_payable    │    250    │           │   ← fee deducted from payable
  │ processing_revenue  │           │    250    │   ← Yagye earned GHS 2.50
  └─────────────────────┴───────────┴───────────┘
  Sum: 250 = 250 ✓

STEP 3 (optional) — Rolling reserve withheld (Ledger.post_reserve_hold/2, 5% = 500):

  Entry:  reserve_hold  (source_type: "reserve_hold")
  ┌─────────────────────┬───────────┬───────────┐
  │ Account             │ Debit     │ Credit    │
  ├─────────────────────┼───────────┼───────────┤
  │ reserve_recovery    │    500    │           │
  │ merchant_reserve    │           │    500    │   ← held in reserve for 30d
  └─────────────────────┴───────────┴───────────┘
  Sum: 500 = 500 ✓

──────────────────────────────────────────────────────────────────────────────

SCENARIO 2: SETTLEMENT BATCH LIFECYCLE (APPROVAL → DISPATCH OR REVERSAL)
  Merchant payable ready for settlement: GHS 97.50 (9,750 pesewas)

STEP 1 — SoD Approval (Ledger.post_batch_approved/1, uses batch.net_amount):

  Entry:  batch_approved  (source_type: "settlement_batch")
  ┌─────────────────────┬───────────┬───────────┐
  │ Account             │ Debit     │ Credit    │
  ├─────────────────────┼───────────┼───────────┤
  │ merchant_payable    │  9,750    │           │   ← liability moved to transit
  │ settlement_approved │           │  9,750    │   ← staged for bank wire
  └─────────────────────┴───────────┴───────────┘
  Sum: 9,750 = 9,750 ✓

STEP 2A — Bank wire dispatched (Ledger.post_batch_dispatched/1):

  Entry:  batch_dispatched  (source_type: "settlement_batch")
  ┌─────────────────────┬───────────┬───────────┐
  │ Account             │ Debit     │ Credit    │
  ├─────────────────────┼───────────┼───────────┤
  │ settlement_approved │  9,750    │           │   ← transit cleared to 0
  │ settlement_pending  │           │  9,750    │   ← receivable cleared
  └─────────────────────┴───────────┴───────────┘
  Sum: 9,750 = 9,750 ✓

STEP 2B (Alternative) — Approved batch rejected or bank dispatch exhausted
                        (Ledger.post_batch_reversed/1):

  Entry:  batch_reversed  (source_type: "settlement_batch", reverses_entry_id set)
  ┌─────────────────────┬───────────┬───────────┐
  │ Account             │ Debit     │ Credit    │
  ├─────────────────────┼───────────┼───────────┤
  │ settlement_approved │  9,750    │           │   ← transit cleared to 0
  │ merchant_payable    │           │  9,750    │   ← liability restored to merchant
  └─────────────────────┴───────────┴───────────┘
  Sum: 9,750 = 9,750 ✓

──────────────────────────────────────────────────────────────────────────────

SCENARIO 3: MERCHANT PAYOUT LIFECYCLE (COMMIT → COMPLETE OR REVERSE)
  Payout amount: GHS 50.00 (5,000 pesewas)

STEP 1 — Payout committed (Ledger.post_payout_committed/1):

  Entry:  payout_committed  (source_type: "payout")
  ┌─────────────────────┬───────────┬───────────┐
  │ Account             │ Debit     │ Credit    │
  ├─────────────────────┼───────────┼───────────┤
  │ merchant_payable    │  5,000    │           │   ← deducted from payable
  │ payout_transit      │           │  5,000    │   ← held in payout_transit
  └─────────────────────┴───────────┴───────────┘

STEP 2A — Payout confirmed by provider (Ledger.post_payout_completed/1):

  Entry:  payout_completed  (source_type: "payout")
  ┌─────────────────────┬───────────┬───────────┐
  │ Account             │ Debit     │ Credit    │
  ├─────────────────────┼───────────┼───────────┤
  │ payout_transit      │  5,000    │           │   ← transit cleared to 0
  │ yagye_float         │           │  5,000    │   ← funds left Yagye float
  └─────────────────────┴───────────┴───────────┘

STEP 2B (Alternative) — Payout failed or returned (Ledger.post_payout_reversed/1):

  Entry:  payout_reversed  (source_type: "payout", reverses_entry_id set)
  ┌─────────────────────┬───────────┬───────────┐
  │ Account             │ Debit     │ Credit    │
  ├─────────────────────┼───────────┼───────────┤
  │ payout_transit      │  5,000    │           │   ← transit cleared to 0
  │ merchant_payable    │           │  5,000    │   ← funds restored to merchant
  └─────────────────────┴───────────┴───────────┘

──────────────────────────────────────────────────────────────────────────────

SCENARIO 4: REFUND + PROPORTIONAL FEE REVERSAL
  Full refund of GHS 100.00 payment (fee was GHS 2.50)
  (Note: if refund requires dual-control approval, ledger postings are deferred
   until Disputes.approve_refund/3 approves the refund.)

STEP 1 — Refund principal reversal (Ledger.post_refund/2):

  Entry:  refund_issued  (source_type: "refund")
  ┌─────────────────────┬───────────┬───────────┐
  │ Account             │ Debit     │ Credit    │
  ├─────────────────────┼───────────┼───────────┤
  │ merchant_payable    │ 10,000    │           │   ← gross reversed from payable
  │ settlement_pending  │           │ 10,000    │   ← offset against PSP pending
  └─────────────────────┴───────────┴───────────┘

STEP 2 — Proportional fee reversal (Ledger.post_fee_reversal/2):

  Entry:  fee_reversal  (source_type: "fee_record")
  ┌─────────────────────┬───────────┬───────────┐
  │ Account             │ Debit     │ Credit    │
  ├─────────────────────┼───────────┼───────────┤
  │ processing_revenue  │    250    │           │   ← Yagye returns the 2.5% fee
  │ merchant_payable    │           │    250    │   ← merchant payable restored to 0
  └─────────────────────┴───────────┴───────────┘

──────────────────────────────────────────────────────────────────────────────

DATABASE SCHEMA (simplified):

  ledger_entries
  ├── id (uuid)
  ├── source_type + source_id      ← "payment", "pay_018e..."
  ├── entry_type                   ← "payment_received", "fee_charged", "fee_reversal", ...
  ├── effective_at (domain date)   ← when it happened
  ├── recorded_at (system date)    ← when DB row was inserted
  └── reverses_entry_id            ← links compensating entry to original entry

  ledger_postings  (bigserial PK — not UUID, for watermarking)
  ├── id bigserial                 ← dense, ordered, used as watermark
  ├── entry_id → ledger_entries
  ├── account_id → ledger_accounts
  ├── direction   ('debit' | 'credit')
  ├── amount      bigint > 0       ← always positive; direction carries sign
  └── merchant_id                  ← denormalized for fast balance queries

  ledger_balances  (materialized cache, verified every 15m by LedgerIntegrityWorker)
  ├── account_id
  ├── balance bigint               ← debit = +amount, credit = -amount
  └── last_posting_id              ← watermark: balance is correct for id <= this
```
