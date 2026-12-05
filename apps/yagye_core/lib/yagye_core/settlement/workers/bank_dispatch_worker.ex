defmodule YagyeCore.Settlement.Workers.BankDispatchWorker do
  @moduledoc """
  Dispatches the net settlement for a merchant's settlement period to their bank
  account in ONE bank transfer, regardless of how many provider batches exist for
  that period.

  Keyed on (merchant_id, currency, mode, period_start, period_end). Oban unique
  args ensure only one job runs per period even when multiple provider batches
  settle concurrently — the last processor to settle triggers the aggregate.

  State machine (called once per period, idempotent):
    all batches ready? → no  → snooze 60 s (wait for stragglers)
    all dispatched?    → yes → :ok (idempotent)
    partial ref?       → yes → stamp remaining (concurrent-worker recovery)
    gate cleared?      → no  → enter_approval_gate on primary batch
    otherwise          → aggregate_and_dispatch

  Approval gate: when aggregate net exceeds the merchant's threshold, the
  primary batch (earliest inserted_at) is put in awaiting_approval. Ops approves
  that batch via the portal → approve_batch_dispatch re-enqueues this worker →
  dispatch_approved_by is set → gate considered cleared.

  Routing priority (non-simulation):
  1. Merchant's default verified PayoutDestination (bank or mobile_money)
  2. MerchantSettlementControls fallback (settlement_msisdn / bank fields)
  """

  use Oban.Worker, queue: :settlement, max_attempts: 5

  require Logger

  import Ecto.Query

  alias Ecto.Multi
  alias YagyeCore.Ledger
  alias YagyeCore.Merchants
  alias YagyeCore.Outbox
  alias YagyeCore.Payments.Providers.ProviderAdapter
  alias YagyeCore.Payments.Schemas.MomoNetworkConfig
  alias YagyeCore.Payouts.Schemas.PayoutDestination
  alias YagyeCore.Providers
  alias YagyeCore.Repo
  alias YagyeCore.Settlement
  alias YagyeCore.Settlement.Schemas.SettlementBatch
  alias YagyeCore.Settlement.Workers.SimulatedReconciliationWorker

  # Maps the uppercased network name (from momo_network_config) to the provider
  # code that holds disbursement credentials.  Shared across all modes — the mode
  # determines which credential row is selected, not which provider code.
  @network_provider_codes %{
    "MTN" => "mtn_momo_gh",
    "TELECEL" => "telecel_cash_gh",
    "VODAFONE" => "telecel_cash_gh",
    "AIRTELTIGO" => "airteltigo_money_gh"
  }

  @impl Oban.Worker
  def perform(%Oban.Job{
        args: %{
          "merchant_id" => merchant_id,
          "currency" => currency,
          "mode" => mode,
          "period_start" => period_start_iso,
          "period_end" => period_end_iso
        },
        attempt: attempt,
        max_attempts: max_attempts
      }) do
    {:ok, period_start, _} = DateTime.from_iso8601(period_start_iso)
    {:ok, period_end, _} = DateTime.from_iso8601(period_end_iso)

    batches = fetch_period_batches(merchant_id, currency, mode, period_start, period_end)

    case dispatch_period(batches, merchant_id) do
      :ok ->
        :ok

      {:snooze, secs} ->
        {:snooze, secs}

      {:error, reason} ->
        if attempt >= max_attempts,
          do: Enum.each(batches, &escalate_dispatch_failure(&1, reason))

        {:error, reason}
    end
  end

  # ── Period fetch ─────────────────────────────────────────────────────────────

  defp fetch_period_batches(merchant_id, currency, mode, period_start, period_end) do
    {:ok, merchant_uuid} = Ecto.UUID.cast(merchant_id)

    Repo.all(
      from b in SettlementBatch,
        where:
          b.merchant_id == ^merchant_uuid and
            b.currency == ^currency and
            b.mode == ^mode and
            b.period_start == ^period_start and
            b.period_end == ^period_end and
            b.state != "failed",
        order_by: [asc: b.inserted_at]
    )
  end

  # ── Dispatch state machine ────────────────────────────────────────────────────

  defp dispatch_period([], _merchant_id), do: :ok

  defp dispatch_period(batches, merchant_id) do
    cond do
      not all_ready?(batches) ->
        {:snooze, 60}

      all_dispatched?(batches) ->
        :ok

      (ref = existing_ref(batches)) != nil ->
        stamp_remaining(batches, ref)

      not approved_for_dispatch?(merchant_id, batches) ->
        enter_approval_gate(hd(batches))

      true ->
        aggregate_and_dispatch(batches)
    end
  end

  defp all_ready?(batches),
    do: Enum.all?(batches, &(&1.state in ["settled", "awaiting_approval"]))

  defp all_dispatched?(batches),
    do: Enum.all?(batches, &is_binary(&1.bank_dispatch_ref))

  defp existing_ref(batches),
    do: Enum.find_value(batches, & &1.bank_dispatch_ref)

  defp approved_for_dispatch?(merchant_id, batches) do
    Enum.any?(batches, &is_binary(&1.dispatch_approved_by)) ||
      gate_cleared_aggregate?(merchant_id, batches)
  end

  defp gate_cleared_aggregate?(merchant_id, batches) do
    case Settlement.get_settlement_controls(merchant_id) do
      nil ->
        true

      %{approval_threshold: nil} ->
        true

      %{approval_threshold: t} ->
        total = Enum.sum(Enum.map(batches, &(&1.net_amount || &1.gross_amount)))
        total < t
    end
  end

  # ── Approval gate ─────────────────────────────────────────────────────────────

  defp enter_approval_gate(%SettlementBatch{} = primary) do
    Multi.new()
    |> Multi.update(:batch, SettlementBatch.awaiting_approval_changeset(primary))
    |> Multi.insert(:outbox, fn %{batch: b} ->
      Outbox.build_changeset(b, "settlement.batch.awaiting_approval", %{
        settlement_code: b.id,
        merchant_code: resolve_merchant_code(b.merchant_id),
        provider_code: resolve_provider_code(b.provider_id),
        mode: b.mode,
        state: "awaiting_approval",
        currency: b.currency,
        gross_amount: b.gross_amount,
        period_start: b.period_start && DateTime.to_iso8601(b.period_start),
        period_end: b.period_end && DateTime.to_iso8601(b.period_end)
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, _} -> :ok
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  # ── Aggregate dispatch ────────────────────────────────────────────────────────

  defp aggregate_and_dispatch(batches) do
    trigger = hd(batches)
    total_net = Enum.sum(Enum.map(batches, &(&1.net_amount || &1.gross_amount)))
    disputed_hold = compute_disputed_hold(batches)
    dispatch_net = total_net - disputed_hold

    if dispatch_net <= 0 do
      Logger.info("[BankDispatchWorker] full period under dispute hold — snoozing",
        trigger_batch_id: trigger.id,
        total_net: total_net,
        disputed_hold: disputed_hold
      )

      {:snooze, 300}
    else
      result =
        if trigger.mode == "simulation" do
          {:ok, "sim_disb_#{trigger.id}"}
        else
          route_disbursement_for_merchant(trigger, dispatch_net)
        end

      case result do
        {:ok, ref} ->
          stamp_all(batches, ref)

        {:error, reason} ->
          Logger.error("[BankDispatchWorker] aggregate dispatch failed",
            trigger_batch_id: trigger.id,
            batch_count: length(batches),
            reason: inspect(reason)
          )

          {:error, reason}
      end
    end
  end

  # Sum of gross amounts for payments that became disputed or chargebacked
  # after their batch was swept.  Deducted from the dispatch total so we do
  # not disburse money for payments that are still under dispute.
  # Fail-open: if the query errors we log a warning and dispatch the full amount
  # rather than blocking settlement for a transient DB issue.
  defp compute_disputed_hold(batches) do
    batch_ids = Enum.map(batches, & &1.id)

    result =
      Repo.one(
        from p in YagyeCore.Payments.Schemas.Payment,
          where: p.settlement_batch_id in ^batch_ids and p.state in ["disputed", "chargebacked"],
          select: coalesce(sum(p.amount), 0)
      )

    case result do
      %Decimal{} = d -> Decimal.to_integer(d)
      n when is_integer(n) -> n
      _ -> 0
    end
  rescue
    err ->
      Logger.warning("[BankDispatchWorker] disputed-hold query failed — dispatching full amount",
        error: inspect(err)
      )

      0
  end

  defp stamp_all(batches, ref) do
    now = DateTime.utc_now()

    result =
      batches
      |> Enum.reduce(Multi.new(), fn batch, multi ->
        multi
        |> Multi.update(
          :"batch_#{batch.id}",
          SettlementBatch.dispatch_changeset(batch, %{dispatch_ref: ref, dispatched_at: now})
        )
        |> Multi.run(:"ledger_#{batch.id}", fn _repo, _ ->
          Ledger.post_batch_dispatched(batch)
        end)
        |> Multi.insert(:"outbox_#{batch.id}", fn changes ->
          b = changes[:"batch_#{batch.id}"]
          build_dispatched_outbox(b, ref, now)
        end)
      end)
      |> Repo.transaction()

    case result do
      {:ok, _} ->
        maybe_schedule_simulated_reconciliation(batches)
        :ok

      {:error, _step, reason, _} ->
        {:error, reason}
    end
  end

  defp maybe_schedule_simulated_reconciliation(batches) do
    batch_ids =
      batches
      |> Enum.filter(&(&1.mode == "simulation"))
      |> Enum.map(& &1.id)

    if batch_ids != [] do
      %{batch_ids: batch_ids}
      |> SimulatedReconciliationWorker.new(schedule_in: 30)
      |> Oban.insert()
      |> case do
        {:ok, _} ->
          :ok

        {:error, reason} ->
          Logger.warning("[BankDispatchWorker] could not schedule simulated reconciliation",
            batch_ids: batch_ids,
            reason: inspect(reason)
          )
      end
    end
  end

  defp stamp_remaining(batches, ref) do
    batches
    |> Enum.reject(&is_binary(&1.bank_dispatch_ref))
    |> stamp_all(ref)
  end

  defp build_dispatched_outbox(batch, ref, now) do
    Outbox.build_changeset(batch, "settlement.batch.dispatched", %{
      settlement_code: batch.id,
      merchant_code: resolve_merchant_code(batch.merchant_id),
      provider_code: resolve_provider_code(batch.provider_id),
      mode: batch.mode,
      state: "dispatched",
      currency: batch.currency,
      gross_amount: batch.gross_amount,
      platform_fees: batch.platform_fees,
      net_amount: batch.net_amount,
      bank_dispatch_ref: ref,
      bank_dispatched_at: DateTime.to_iso8601(now),
      value_date: Date.to_iso8601(DateTime.to_date(now)),
      period_start: batch.period_start && DateTime.to_iso8601(batch.period_start),
      period_end: batch.period_end && DateTime.to_iso8601(batch.period_end),
      payment_count: batch.payment_count
    })
  end

  # ── Failure escalation ────────────────────────────────────────────────────────

  defp escalate_dispatch_failure(%SettlementBatch{} = batch, reason) do
    Multi.new()
    |> Multi.update(:batch, SettlementBatch.transition_changeset(batch, "failed"))
    |> Multi.run(:ledger, fn _repo, %{batch: b} -> Ledger.post_batch_reversed(b) end)
    |> Multi.run(:unstamp, fn _repo, %{batch: b} ->
      Repo.update_all(
        from(p in YagyeCore.Payments.Schemas.Payment, where: p.settlement_batch_id == ^b.id),
        set: [settlement_batch_id: nil]
      )

      {:ok, :unstamped}
    end)
    |> Multi.insert(:outbox, fn %{batch: b} ->
      Outbox.build_changeset(b, "settlement.batch.dispatch_exhausted", %{
        batch_id: b.id,
        merchant_code: resolve_merchant_code(b.merchant_id),
        provider_code: resolve_provider_code(b.provider_id),
        currency: b.currency,
        gross_amount: b.gross_amount,
        net_amount: b.net_amount,
        mode: b.mode
      })
    end)
    |> Repo.transaction()

    Logger.error("[BankDispatchWorker] all retries exhausted — batch marked failed",
      batch_id: batch.id,
      reason: inspect(reason)
    )
  end

  # ── Routing ───────────────────────────────────────────────────────────────────

  defp route_disbursement_for_merchant(batch, amount) do
    payout_dest =
      from(d in PayoutDestination,
        where:
          d.merchant_id == ^batch.merchant_id and
            d.verification_state == "verified" and
            d.is_default == true and
            d.active == true,
        limit: 1
      )
      |> Repo.one()

    case payout_dest do
      %PayoutDestination{kind: "mobile_money"} = dest ->
        disburse_to_momo_dest(batch, dest, amount)

      %PayoutDestination{kind: "bank"} = dest ->
        disburse_to_bank_dest(batch, dest, amount)

      nil ->
        route_disbursement(batch, Settlement.get_settlement_controls(batch.merchant_id), amount)
    end
  end

  defp disburse_to_momo_dest(batch, dest, amount) do
    case PayoutDestination.decrypt_details(dest) do
      {:ok, %{"msisdn" => msisdn}} ->
        with {:ok, provider} <- provider_for_msisdn(msisdn),
             {:ok, credential} <-
               Providers.fetch_credential_for_status_check(provider.id, nil, batch.mode) do
          call_mobile_disbursement(batch, msisdn, credential, amount, provider)
        end

      _ ->
        {:error, :destination_decrypt_failed}
    end
  end

  defp disburse_to_bank_dest(batch, dest, amount) do
    case PayoutDestination.decrypt_details(dest) do
      {:ok, %{"bank_code" => bc, "account_number" => an} = details} ->
        with {:ok, credential} <- fetch_paystack_credential(batch.mode) do
          call_bank_disbursement(batch, bc, an, details["account_name"], credential, amount)
        end

      _ ->
        {:error, :destination_decrypt_failed}
    end
  end

  defp route_disbursement(batch, %{settlement_msisdn: msisdn}, amount)
       when is_binary(msisdn) and msisdn != "" do
    with {:ok, provider} <- provider_for_msisdn(msisdn),
         {:ok, credential} <-
           Providers.fetch_credential_for_status_check(provider.id, nil, batch.mode) do
      call_mobile_disbursement(batch, msisdn, credential, amount, provider)
    end
  end

  defp route_disbursement(
         batch,
         %{
           settlement_bank_code: bank_code,
           settlement_account_number: account_number,
           settlement_account_name: name
         },
         amount
       )
       when is_binary(bank_code) and is_binary(account_number) do
    with {:ok, credential} <- fetch_paystack_credential(batch.mode) do
      call_bank_disbursement(batch, bank_code, account_number, name, credential, amount)
    end
  end

  defp route_disbursement(_batch, _controls, _amount), do: {:error, :no_settlement_method}

  defp call_mobile_disbursement(batch, msisdn, credential, amount, provider) do
    adapter = ProviderAdapter.for_provider(provider)
    :code.ensure_loaded(adapter)

    if function_exported?(adapter, :disburse, 2) do
      params = %{
        amount: amount,
        currency: batch.currency,
        reference: batch.id,
        recipient_msisdn: msisdn
      }

      run_disburse(adapter, params, credential)
    else
      Logger.warning("[BankDispatchWorker] provider #{provider.code} has no disburse/2",
        batch_id: batch.id
      )

      {:error, :no_disburse_impl}
    end
  end

  # Detects the MoMo network from the MSISDN prefix (via momo_network_config) and
  # returns the Provider struct for that network.  Used for disbursement routing so
  # the credential and adapter always match the RECIPIENT's network, not whichever
  # batch happened to be inserted first (the trigger batch).
  defp provider_for_msisdn(msisdn) do
    prefix = String.slice(msisdn, 0, 3)

    case Repo.one(
           from c in MomoNetworkConfig,
             where: ^prefix in c.msisdn_prefixes,
             limit: 1
         ) do
      nil ->
        {:error, {:unknown_msisdn_prefix, prefix}}

      %{network: network} ->
        case Map.get(@network_provider_codes, String.upcase(network)) do
          nil -> {:error, {:no_provider_for_network, network}}
          code -> Providers.get_provider_by_code(code)
        end
    end
  end

  defp call_bank_disbursement(batch, bank_code, account_number, name, credential, amount) do
    params = %{
      amount: amount,
      currency: batch.currency,
      reference: batch.id,
      recipient_bank_code: bank_code,
      recipient_account_number: account_number,
      recipient_name: name || ""
    }

    run_disburse(YagyeCore.Payments.Adapters.PaystackAdapter, params, credential)
  end

  defp fetch_paystack_credential(mode) do
    Providers.fetch_credential_for_psp("paystack", mode)
  end

  defp run_disburse(adapter, params, credential) do
    case adapter.disburse(params, credential) do
      {:ok, %{provider_reference: ref}} -> {:ok, ref}
      {:pending, %{provider_reference: ref}} -> {:ok, ref}
      {:error, _} = err -> err
    end
  end

  defp resolve_provider_code(provider_id) do
    case Providers.get_provider(provider_id) do
      {:ok, provider} -> provider.code
      _ -> nil
    end
  end

  defp resolve_merchant_code(merchant_id) do
    case Merchants.get_merchant_by_id(merchant_id) do
      {:ok, merchant} -> merchant.public_id
      _ -> nil
    end
  end
end
