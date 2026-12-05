defmodule YagyeCore.Settlement.Workers.SimulatedReconciliationWorker do
  @moduledoc false

  # Closes the payout lifecycle for simulation-mode batches by emitting a
  # settlement.batch.recon_result event with state "reconciled" and no breaks.
  #
  # In production, reconciliation is driven by provider settlement reports
  # ingested via ReconciliationRunWorker → ReconciliationSettlementWorker.
  # In simulation there are no real provider reports, so this worker fires
  # ~30 seconds after BankDispatchWorker stamps batches with a fake dispatch
  # ref, completing the cycle so the portal clears in_transit to zero.

  use Oban.Worker, queue: :settlement, max_attempts: 3

  require Logger

  import Ecto.Query

  alias YagyeCore.Merchants
  alias YagyeCore.Outbox
  alias YagyeCore.Providers
  alias YagyeCore.Repo
  alias YagyeCore.Settlement.Schemas.SettlementBatch

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"batch_ids" => batch_ids}}) do
    batches =
      Repo.all(
        from b in SettlementBatch,
          where: b.id in ^batch_ids and b.mode == "simulation",
          where: not is_nil(b.bank_dispatch_ref)
      )

    Enum.each(batches, &emit_reconciled/1)
    :ok
  end

  defp emit_reconciled(%SettlementBatch{} = batch) do
    net = batch.net_amount || batch.gross_amount

    Outbox.build_changeset(batch, "settlement.batch.recon_result", %{
      settlement_code: batch.id,
      merchant_code: resolve_merchant_code(batch.merchant_id),
      provider_code: resolve_provider_code(batch.provider_id),
      mode: batch.mode,
      state: "reconciled",
      currency: batch.currency,
      net_amount: net,
      reported_net: net,
      variance: 0,
      break_count: 0,
      matched_count: batch.payment_count || 0,
      period_start: batch.period_start && DateTime.to_iso8601(batch.period_start),
      period_end: batch.period_end && DateTime.to_iso8601(batch.period_end),
      item_count: batch.payment_count
    })
    |> Repo.insert()
    |> case do
      {:ok, _} ->
        :ok

      {:error, reason} ->
        Logger.error("[SimulatedReconciliationWorker] outbox insert failed",
          batch_id: batch.id,
          reason: inspect(reason)
        )

        {:error, reason}
    end
  end

  defp resolve_merchant_code(merchant_id) do
    case Merchants.get_merchant_by_id(merchant_id) do
      {:ok, merchant} -> merchant.public_id
      _ -> nil
    end
  end

  defp resolve_provider_code(provider_id) do
    case Providers.get_provider(provider_id) do
      {:ok, provider} -> provider.code
      _ -> nil
    end
  end
end
