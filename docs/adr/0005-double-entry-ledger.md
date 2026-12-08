# ADR-0005: Double-Entry Ledger as the Accounting Model

**Date:** 2026-08-17
**Status:** Accepted

## Context

Yagye moves money: it collects from payers, holds funds in float accounts, pays out
to merchants, deducts fees, and reconciles against gateway settlement files. Any
system that moves money must answer two questions with certainty:

1. Where is every minor unit at any point in time?
2. How did it get there?

Two accounting models were considered:

**Option A — Running balance**: each account stores a single `balance` column.
A payment debits one row and credits another. Simple to implement; fast to read.
The problem: a balance is a snapshot. If a bug or race condition corrupts it,
there is no way to reconstruct the correct value — the history is gone. Running
balances fail audits.

**Option B — Double-entry ledger**: every movement of money is recorded as a pair
of journal entries — one debit and one credit — so that debits always equal credits
across the system. Balances are derived by summing entries, not stored. The ledger
is append-only; nothing is ever updated or deleted.

Double-entry bookkeeping has been the standard for financial accounting since the
15th century. Every regulated payment institution uses it.

## Decision

All financial state in Yagye is stored in a **double-entry ledger** (`YagyeCore.Ledger`) backed by four tables (`ledger_accounts`, `ledger_entries`, `ledger_postings`, and `ledger_balances`):

- Every financial event creates an immutable header row in **`ledger_entries`** (`source_type`, `source_id`, `entry_type`, `effective_at`, `recorded_at`, `reverses_entry_id`) and two or more balanced rows in **`ledger_postings`** (`entry_id`, `account_id`, `direction` in `'debit' | 'credit'`, `amount > 0`, `merchant_id`).
- Both `ledger_entries` and `ledger_postings` are **strictly append-only**. A database trigger rejects `UPDATE` and `DELETE` on `ledger_postings`, and a `DEFERRABLE INITIALLY DEFERRED` constraint trigger asserts `SUM(debits) == SUM(credits)` per `entry_id` at `COMMIT` time.
- **Account types** in `ledger_accounts` (`account_type`):
  - `settlement_pending` — funds confirmed by PSP awaiting settlement sweep (`allows_negative: true` while clearing against float).
  - `merchant_payable` — net liability owed to a specific merchant (`allows_negative: false`).
  - `settlement_approved` — transit account holding funds for a settlement batch approved under Segregation of Duties (SoD) while `BankDispatchWorker` dispatches the bank wire (`allows_negative: false`).
  - `processing_revenue` — Yagye's platform fee revenue (`allows_negative: true`).
  - `payout_transit` — transit account holding funds committed to an in-flight merchant payout (`allows_negative: false`).
  - `yagye_float` — Yagye's external PSP/bank float position (`allows_negative: true`).
  - `merchant_reserve` — rolling reserve held back from merchant payouts (`allows_negative: false`).
  - `reserve_recovery` — offset account for reserve holds and releases (`allows_negative: true`).
  - `escrow_held` — funds locked in escrow for an active chargeback/dispute (`allows_negative: false`).
  - `reconciliation_suspense` — temporary holding account for reconciliation discrepancies (`allows_negative: true`).
- **Materialised balance cache (`ledger_balances`)**:
  - While `ledger_postings` is the authoritative source of truth, `ledger_balances` maintains a materialised running balance (`balance`, `last_posting_id` watermark) updated atomically inside the same `Ecto.Multi` transaction via `INSERT ... ON CONFLICT (account_id) DO UPDATE`.
  - Sign convention in `ledger_balances`: `debit` adds `+amount` and `credit` adds `-amount` (so a credit-normal account like `merchant_payable` with GHS 100 owed has raw `balance = -10000`, surfaced as `+10000` by `Ledger.get_merchant_payable_balance/2`).
- **Idempotency & Compensating Reversals**:
  - Every double-entry function routes through `Ledger.post_double_entry/1`, which enforces idempotency on `(source_type, source_id, entry_type)` and skips posting insertion + balance updates if postings already exist for that entry.
  - Failures or refunds never mutate historical rows; they append compensating entries (`refund_issued`, `fee_reversal`, `payout_reversed`, `batch_reversed`, `reconciliation_correction`) with `reverses_entry_id` linking back to the original entry where applicable.
- **Continuous Invariant & Transit Watchdog (`LedgerIntegrityWorker`)**:
  - An Oban cron worker runs every 15 minutes (`Ledger.verify_integrity/1`) to verify 4 invariants across the database: (1) zero unbalanced entries, (2) zero drift between `ledger_balances.balance` and `SUM(ledger_postings)`, (3) zero non-negative violations on `allows_negative = false` accounts, and (4) zero transit accounts (`payout_transit`, `settlement_approved`) stuck non-zero past the staleness cutoff.

## Consequences

### Positive
- The ledger is self-auditing: `SUM(all debits) == SUM(all credits)` is a
  constraint that can be asserted at any time and at any granularity.
- Any balance can be reconstructed from scratch by replaying the journal entries,
  regardless of how many bugs have been fixed in the interim.
- Regulatory reporting and external audits can be satisfied by querying the ledger
  directly — no separate reporting tables needed.
- Concurrent writes are safe: inserts to `journal_entries` do not require
  read-modify-write cycles, eliminating a class of race conditions that plague
  running-balance designs.
- **Balance reads are O(1) regardless of posting volume.** `ledger_balances`
  maintains one row per account updated atomically on every posting via
  `SELECT FOR UPDATE` + `UPDATE … SET balance = balance + delta`. Reading a
  merchant's balance (`Ledger.get_balance/1`, `Ledger.merchant_payable_balance/3`)
  is always a single primary-key lookup — it never scans `ledger_postings`. The
  full `SUM()` scan over postings is performed only by the `LedgerIntegrityWorker`
  drift check, which runs on a 15-minute schedule and is explicitly not on the
  hot path.

### Negative / Trade-offs
- The schema is more complex than a simple `accounts.balance` column. Every
  transaction requires careful construction of the correct debit/credit pair.
- Developers unfamiliar with double-entry bookkeeping require onboarding before
  contributing to ledger-touching code. Domain knowledge cannot be assumed.
