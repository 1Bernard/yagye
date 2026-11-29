defmodule YagyeCore.Ledger.Workers.LedgerIntegrityWorker do
  @moduledoc """
  Periodic financial control worker that audits the double-entry ledger for
  accounting invariant violations and aged in-flight transit balances:

  1. **Zero-sum entry invariant**: every `ledger_entries` row has `SUM(debit) == SUM(credit)`.
  2. **Materialized balance parity**: every `ledger_balances.balance` equals the
     exact signed sum of its `ledger_postings`.
  3. **Non-negative account guard**: accounts with `allows_negative == false`
     never hold a balance of the opposite sign to their `normal_balance`.
  4. **Stuck transit account watchdog**: temporary transit accounts
     (`payout_transit`, `settlement_approved`) do not hold non-zero balances
     longer than `@stuck_transit_hours` (48h default).
  """

  use Oban.Worker, queue: :reconciliation, max_attempts: 1

  require Logger
  require OpenTelemetry.Tracer

  alias YagyeCore.Ledger

  @stuck_transit_hours 48

  @impl Oban.Worker
  def perform(_job) do
    OpenTelemetry.Tracer.with_span "ledger.integrity_audit" do
      report = Ledger.verify_integrity(stuck_hours: @stuck_transit_hours)

      if clean?(report) do
        Logger.info("ledger.integrity_audit.passed")
      else
        Logger.error("ledger.integrity_audit.violations_detected",
          unbalanced_entries_count: length(report.unbalanced_entries),
          balance_drifts_count: length(report.balance_drifts),
          negative_violations_count: length(report.negative_violations),
          stuck_transit_count: length(report.stuck_transit_accounts)
        )
      end

      :ok
    end
  end

  defp clean?(report) do
    report.unbalanced_entries == [] and
      report.balance_drifts == [] and
      report.negative_violations == [] and
      report.stuck_transit_accounts == []
  end
end
