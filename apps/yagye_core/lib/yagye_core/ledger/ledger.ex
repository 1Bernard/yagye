defmodule YagyeCore.Ledger do
  @moduledoc false

  require OpenTelemetry.Tracer

  import Ecto.Query

  alias YagyeCore.Disputes.Schemas.{Dispute, Refund}
  alias YagyeCore.Ledger.Schemas.{Account, Balance, Entry, Posting}
  alias YagyeCore.Payments.Schemas.{Payment, PaymentAttempt}
  alias YagyeCore.Payouts.Schemas.Payout
  alias YagyeCore.Pricing.Schemas.FeeRecord
  alias YagyeCore.Reconciliation.Schemas.ReconciliationBreak
  alias YagyeCore.Repo
  alias YagyeCore.Reserves.Schemas.ReserveHold
  alias YagyeCore.Settlement.Schemas.SettlementBatch

  # ── Public API ───────────────────────────────────────────────────────────────

  # Posts the "payment_settled" journal entry when a payment succeeds.
  # Must be called within the handle_provider_response transaction so the
  # ledger write and the payment state change are atomic.
  #
  # Accounts created on demand (idempotent via ON CONFLICT DO NOTHING).
  # Balance updated via SELECT FOR UPDATE + atomic delta — no race.
  #
  # Debit  : settlement_pending — we are owed funds from the provider (asset ↑)
  # Credit : merchant_payable   — we owe the merchant net funds (liability ↑)
  #
  # When the merchant supplied their own PSP credentials, the PSP settles directly
  # to the merchant's account — Yagye never holds the float. Skip the settlement
  # entry; the orchestration fee is captured separately via post_fee_deduction.
  # For platform credentials (native rails and Yagye's own PSP accounts), Yagye
  # collects and settles, so the full settlement entry is recorded.
  def post_payment_settled(%Payment{} = payment, %PaymentAttempt{} = attempt) do
    if attempt.credential_source == "merchant" do
      {:ok, :no_settlement}
    else
      do_post_payment_settled(payment, attempt)
    end
  end

  defp do_post_payment_settled(%Payment{} = payment, %PaymentAttempt{} = attempt) do
    OpenTelemetry.Tracer.with_span "ledger.post_settlement" do
      post_double_entry(%{
        entry: %{
          mode: payment.mode,
          currency: payment.currency,
          entry_type: "payment_settled",
          source_type: "payment",
          source_id: payment.id,
          description: "Payment settled: #{payment.public_id}",
          correlation_id: payment.public_id
        },
        debit_account:
          provider_settlement_pending_spec(attempt.provider_id, payment.currency, payment.mode),
        credit_account:
          merchant_payable_spec(payment.merchant_id, payment.currency, payment.mode),
        amount: payment.amount,
        debit_merchant_id: payment.merchant_id,
        credit_merchant_id: payment.merchant_id
      })
    end
  end

  @doc """
  Posts the "refund_issued" reversal entry when a refund is processed.

  Must be called within the Disputes.create_refund (or approve_refund) transaction.

  Reverses the original payment_settled entry:
    Debit  : merchant_payable   — reduce what we owe the merchant (liability ↓)
    Credit : settlement_pending — reduce what we're owed from provider (asset ↓)
  """
  def post_refund(%Payment{} = payment, %PaymentAttempt{} = attempt, %Refund{} = refund) do
    OpenTelemetry.Tracer.with_span "ledger.post_refund" do
      post_double_entry(%{
        entry: %{
          mode: payment.mode,
          currency: payment.currency,
          entry_type: "refund_issued",
          source_type: "refund",
          source_id: refund.id,
          description: "Refund issued: #{refund.public_id} for #{payment.public_id}",
          correlation_id: payment.public_id
        },
        debit_account: merchant_payable_spec(payment.merchant_id, payment.currency, payment.mode),
        credit_account:
          provider_settlement_pending_spec(attempt.provider_id, payment.currency, payment.mode),
        amount: refund.amount,
        debit_merchant_id: payment.merchant_id,
        credit_merchant_id: payment.merchant_id
      })
    end
  end

  @doc """
  Posts the "refund_failed_reversal" entry when a provider refund fails after
  `refund_issued` was already posted to the ledger.

  Reverses `post_refund/3`:
    Debit  : settlement_pending — restore receivable from provider
    Credit : merchant_payable   — restore funds to the merchant's payable balance
  """
  def post_refund_failed_reversal(
        %Payment{} = payment,
        %PaymentAttempt{} = attempt,
        %Refund{} = refund
      ) do
    OpenTelemetry.Tracer.with_span "ledger.post_refund_failed_reversal" do
      case Repo.get_by(Entry,
             source_type: "refund",
             source_id: refund.id,
             entry_type: "refund_issued"
           ) do
        nil ->
          {:ok, :not_posted}

        original_entry ->
          post_double_entry(%{
            entry: %{
              mode: payment.mode,
              currency: payment.currency,
              entry_type: "refund_failed_reversal",
              source_type: "refund",
              source_id: refund.id,
              reverses_entry_id: original_entry.id,
              description: "Refund failed reversal: #{refund.public_id} for #{payment.public_id}",
              correlation_id: payment.public_id
            },
            debit_account:
              provider_settlement_pending_spec(
                attempt.provider_id,
                payment.currency,
                payment.mode
              ),
            credit_account:
              merchant_payable_spec(payment.merchant_id, payment.currency, payment.mode),
            amount: refund.amount,
            debit_merchant_id: payment.merchant_id,
            credit_merchant_id: payment.merchant_id
          })
      end
    end
  end

  @doc """
  Posts the "chargeback_posted" journal entry when a dispute is lost.

  Mirrors post_refund: the merchant's payable balance is debited (they bear the loss)
  and the provider's settlement_pending account is credited.

  Debit  : merchant_payable   — reduce what we owe the merchant (liability ↓)
  Credit : settlement_pending — reduce what we're owed from provider (asset ↓)
  """
  def post_chargeback(%Payment{} = payment, %PaymentAttempt{} = attempt, %Dispute{} = dispute) do
    OpenTelemetry.Tracer.with_span "ledger.post_chargeback" do
      post_double_entry(%{
        entry: %{
          mode: payment.mode,
          currency: payment.currency,
          entry_type: "chargeback_posted",
          source_type: "dispute",
          source_id: dispute.id,
          description: "Chargeback posted: #{dispute.public_id} for #{payment.public_id}",
          correlation_id: payment.public_id
        },
        debit_account: merchant_payable_spec(payment.merchant_id, payment.currency, payment.mode),
        credit_account:
          provider_settlement_pending_spec(attempt.provider_id, payment.currency, payment.mode),
        amount: dispute.amount,
        debit_merchant_id: payment.merchant_id,
        credit_merchant_id: payment.merchant_id
      })
    end
  end

  @doc """
  Posts the "batch_approved" journal entry when a settlement batch is approved for disbursement.

  Must be called within the SettlementProcessorWorker transaction so the ledger
  write and the batch state transition are atomic.

  Debit  : merchant_payable    — reduce the merchant's outstanding payable (liability ↓)
  Credit : settlement_approved — funds committed for wire transfer (liability ↑)
  """
  def post_batch_approved(%SettlementBatch{} = batch) do
    amount = batch_ledger_amount(batch)

    OpenTelemetry.Tracer.with_span "ledger.post_batch_approved" do
      post_double_entry(%{
        entry: %{
          mode: batch.mode,
          currency: batch.currency,
          entry_type: "batch_approved",
          source_type: "settlement_batch",
          source_id: batch.id,
          description: "Batch approved for settlement: #{batch.id}",
          correlation_id: batch.id
        },
        debit_account: merchant_payable_spec(batch.merchant_id, batch.currency, batch.mode),
        credit_account: settlement_approved_spec(batch.merchant_id, batch.currency, batch.mode),
        amount: amount,
        debit_merchant_id: batch.merchant_id,
        credit_merchant_id: batch.merchant_id
      })
    end
  end

  @doc """
  Posts the "batch_dispatched" journal entry when the wire is sent to the bank.

  Closes the double-entry loop opened by `post_batch_approved/1`:
    Debit  : settlement_approved — committed funds have been wired (liability ↓)
    Credit : settlement_pending  — reduce provider float we were owed (asset ↓)
  """
  def post_batch_dispatched(%SettlementBatch{} = batch) do
    amount = batch_ledger_amount(batch)

    OpenTelemetry.Tracer.with_span "ledger.post_batch_dispatched" do
      post_double_entry(%{
        entry: %{
          mode: batch.mode,
          currency: batch.currency,
          entry_type: "batch_dispatched",
          source_type: "settlement_batch",
          source_id: batch.id,
          description: "Batch wire dispatched: #{batch.id}",
          correlation_id: batch.id
        },
        debit_account: settlement_approved_spec(batch.merchant_id, batch.currency, batch.mode),
        credit_account:
          provider_settlement_pending_spec(batch.provider_id, batch.currency, batch.mode),
        amount: amount,
        debit_merchant_id: batch.merchant_id,
        credit_merchant_id: batch.merchant_id
      })
    end
  end

  @doc """
  Posts the "batch_reversed" journal entry when an approved settlement batch is
  rejected by an approver or permanently fails dispatch after exhausting retries.

  Reverses `post_batch_approved/1` so `settlement_approved` returns to zero and
  the merchant's payable balance is restored:
    Debit  : settlement_approved — release committed wire staging (liability ↓)
    Credit : merchant_payable    — restore merchant's payable balance (liability ↑)
  """
  def post_batch_reversed(%SettlementBatch{} = batch) do
    OpenTelemetry.Tracer.with_span "ledger.post_batch_reversed" do
      case Repo.get_by(Entry,
             source_type: "settlement_batch",
             source_id: batch.id,
             entry_type: "batch_approved"
           ) do
        nil ->
          {:ok, :not_committed}

        approved_entry ->
          amount = entry_posting_amount(approved_entry.id) || batch_ledger_amount(batch)

          post_double_entry(%{
            entry: %{
              mode: batch.mode,
              currency: batch.currency,
              entry_type: "batch_reversed",
              source_type: "settlement_batch",
              source_id: batch.id,
              reverses_entry_id: approved_entry.id,
              description: "Batch dispatch reversed: #{batch.id}",
              correlation_id: batch.id
            },
            debit_account:
              settlement_approved_spec(batch.merchant_id, batch.currency, batch.mode),
            credit_account: merchant_payable_spec(batch.merchant_id, batch.currency, batch.mode),
            amount: amount,
            debit_merchant_id: batch.merchant_id,
            credit_merchant_id: batch.merchant_id
          })
      end
    end
  end

  def get_balance(account_id) do
    case Repo.get(Balance, account_id) do
      nil -> {:ok, 0}
      bal -> {:ok, bal.balance}
    end
  end

  @doc """
  Returns the current ledger balance of a merchant's payable account as a positive
  credit balance (what Yagye owes the merchant).
  Returns {:ok, nil} if the merchant has never received a payment (no account yet).
  """
  def merchant_payable_balance(merchant_id, currency, mode) do
    query =
      from(a in Account,
        join: b in Balance,
        on: b.account_id == a.id,
        where:
          a.account_type == "merchant_payable" and
            a.scope_type == "merchant" and
            a.scope_id == ^merchant_id and
            a.currency == ^currency and
            a.mode == ^mode,
        select: -b.balance
      )

    {:ok, Repo.one(query)}
  end

  def get_account(code) do
    case Repo.get_by(Account, code: code) do
      nil -> {:error, :not_found}
      account -> {:ok, account}
    end
  end

  @doc """
  Posts a reconciliation correction entry.

  `direction` in opts:
    - `"credit_merchant"` — provider owes merchant more (debit suspense, credit payable)
    - `"debit_merchant"` — merchant was overpaid (debit payable, credit suspense)
  """
  def post_correction(%ReconciliationBreak{} = break, opts) do
    amount = opts[:amount] || opts["amount"]
    direction = opts[:direction] || opts["direction"] || "credit_merchant"

    suspense_spec = %{
      account_type: "reconciliation_suspense",
      normal_balance: "debit",
      scope_type: "merchant",
      scope_id: break.merchant_id,
      currency: break.currency,
      mode: break.mode,
      allows_negative: true
    }

    payable_spec = merchant_payable_spec(break.merchant_id, break.currency, break.mode)

    {debit_spec, credit_spec} =
      if direction == "credit_merchant",
        do: {suspense_spec, payable_spec},
        else: {payable_spec, suspense_spec}

    OpenTelemetry.Tracer.with_span "ledger.post_correction" do
      post_double_entry(%{
        entry: %{
          mode: break.mode,
          currency: break.currency,
          entry_type: "reconciliation_correction",
          source_type: "reconciliation_break",
          source_id: break.id,
          description: "Reconciliation correction: #{break.public_id}",
          correlation_id: break.public_id
        },
        debit_account: debit_spec,
        credit_account: credit_spec,
        amount: amount,
        debit_merchant_id: break.merchant_id,
        credit_merchant_id: break.merchant_id
      })
    end
  end

  @doc """
  Posts the "fee_deduction" journal entry when a platform fee is computed.

  Must be called in the same transaction as post_payment_settled so the fee
  deduction is atomic with the payment settlement.

  Debit  : merchant_payable    — reduce what we owe the merchant by the fee
  Credit : processing_revenue  — Yagye earns the processing fee (platform-scoped)
  """
  def post_fee_deduction(%Payment{} = payment, %FeeRecord{} = fee_record) do
    OpenTelemetry.Tracer.with_span "ledger.post_fee_deduction" do
      post_double_entry(%{
        entry: %{
          mode: payment.mode,
          currency: fee_record.currency,
          entry_type: "fee_deduction",
          source_type: "fee_record",
          source_id: fee_record.id,
          description:
            "Fee deduction: #{fee_record.amount} #{fee_record.currency} for #{payment.public_id}",
          correlation_id: payment.public_id
        },
        debit_account: merchant_payable_spec(payment.merchant_id, payment.currency, payment.mode),
        credit_account: processing_revenue_spec(fee_record.currency, payment.mode),
        amount: fee_record.amount,
        debit_merchant_id: payment.merchant_id,
        credit_merchant_id: payment.merchant_id
      })
    end
  end

  @doc """
  Posts the "fee_deduction" journal entry when a disbursement fee is computed.

  Same double-entry as `post_fee_deduction/2` for payments:
    Debit  : merchant_payable    — reduce what we owe the merchant by the fee
    Credit : processing_revenue  — Yagye earns the disbursement fee (platform-scoped)
  """
  def post_disbursement_fee_deduction(%Payout{} = payout, %FeeRecord{} = fee_record) do
    OpenTelemetry.Tracer.with_span "ledger.post_disbursement_fee_deduction" do
      post_double_entry(%{
        entry: %{
          mode: payout.mode,
          currency: fee_record.currency,
          entry_type: "fee_deduction",
          source_type: "fee_record",
          source_id: fee_record.id,
          description:
            "Disbursement fee: #{fee_record.amount} #{fee_record.currency} for #{payout.public_id}",
          correlation_id: payout.public_id
        },
        debit_account: merchant_payable_spec(payout.merchant_id, payout.currency, payout.mode),
        credit_account: processing_revenue_spec(fee_record.currency, payout.mode),
        amount: fee_record.amount,
        debit_merchant_id: payout.merchant_id,
        credit_merchant_id: payout.merchant_id
      })
    end
  end

  @doc """
  Posts the "fee_reversal" journal entry when a refund reverses a platform fee.

  Reverses `post_fee_deduction/2`:
    Debit  : processing_revenue — reduce Yagye's platform fee revenue (revenue ↓)
    Credit : merchant_payable   — restore the refunded fee to the merchant (liability ↑)
  """
  def post_fee_reversal(%Payment{} = payment, %FeeRecord{amount: amount} = reversal_record)
      when is_integer(amount) and amount > 0 do
    OpenTelemetry.Tracer.with_span "ledger.post_fee_reversal" do
      post_double_entry(%{
        entry: %{
          mode: payment.mode,
          currency: reversal_record.currency,
          entry_type: "fee_reversal",
          source_type: "fee_record",
          source_id: reversal_record.id,
          description:
            "Fee reversal: #{reversal_record.amount} #{reversal_record.currency} for #{payment.public_id}",
          correlation_id: payment.public_id
        },
        debit_account: processing_revenue_spec(reversal_record.currency, payment.mode),
        credit_account:
          merchant_payable_spec(payment.merchant_id, payment.currency, payment.mode),
        amount: reversal_record.amount,
        debit_merchant_id: payment.merchant_id,
        credit_merchant_id: payment.merchant_id
      })
    end
  end

  def post_fee_reversal(_payment, _reversal_record), do: {:ok, :zero_fee_reversal}

  @doc """
  Reverses a `fee_reversal` ledger entry when a provider refund fails after
  the fee reversal had already been credited to the merchant.
  """
  def post_fee_reversal_rollback(
        %Payment{} = payment,
        %FeeRecord{amount: amount} = reversal_record
      )
      when is_integer(amount) and amount > 0 do
    OpenTelemetry.Tracer.with_span "ledger.post_fee_reversal_rollback" do
      case Repo.get_by(Entry,
             source_type: "fee_record",
             source_id: reversal_record.id,
             entry_type: "fee_reversal"
           ) do
        nil ->
          {:ok, :not_posted}

        original_entry ->
          post_double_entry(%{
            entry: %{
              mode: payment.mode,
              currency: reversal_record.currency,
              entry_type: "fee_reversal_rollback",
              source_type: "fee_record",
              source_id: reversal_record.id,
              reverses_entry_id: original_entry.id,
              description:
                "Fee reversal rollback: #{reversal_record.amount} #{reversal_record.currency} for #{payment.public_id}",
              correlation_id: payment.public_id
            },
            debit_account:
              merchant_payable_spec(payment.merchant_id, payment.currency, payment.mode),
            credit_account: processing_revenue_spec(reversal_record.currency, payment.mode),
            amount: reversal_record.amount,
            debit_merchant_id: payment.merchant_id,
            credit_merchant_id: payment.merchant_id
          })
      end
    end
  end

  def post_fee_reversal_rollback(_payment, _reversal_record), do: {:ok, :zero_fee_reversal}

  @doc """
  Posts the "payout_committed" entry when a payout is being submitted to a provider.

  Debit  : merchant_payable  — reduce the outstanding merchant payable (liability ↓)
  Credit : payout_transit    — funds in-flight to merchant (liability ↑ until confirmed)
  """
  def post_payout_committed(%Payout{} = payout) do
    OpenTelemetry.Tracer.with_span "ledger.post_payout_committed" do
      post_double_entry(%{
        entry: %{
          mode: payout.mode,
          currency: payout.currency,
          entry_type: "payout_committed",
          source_type: "payout",
          source_id: payout.id,
          description: "Payout committed: #{payout.public_id}",
          correlation_id: payout.public_id
        },
        debit_account: merchant_payable_spec(payout.merchant_id, payout.currency, payout.mode),
        credit_account: payout_transit_spec(payout.merchant_id, payout.currency, payout.mode),
        amount: payout.amount,
        debit_merchant_id: payout.merchant_id,
        credit_merchant_id: payout.merchant_id
      })
    end
  end

  @doc """
  Posts the "payout_completed" entry when a payout is confirmed paid by the provider.

  Debit  : payout_transit  — clear the in-flight balance (liability ↓)
  Credit : yagye_float     — Yagye's float decreases as funds leave (asset ↓)
  """
  def post_payout_completed(%Payout{} = payout) do
    OpenTelemetry.Tracer.with_span "ledger.post_payout_completed" do
      post_double_entry(%{
        entry: %{
          mode: payout.mode,
          currency: payout.currency,
          entry_type: "payout_completed",
          source_type: "payout",
          source_id: payout.id,
          description: "Payout completed: #{payout.public_id}",
          correlation_id: payout.public_id
        },
        debit_account: payout_transit_spec(payout.merchant_id, payout.currency, payout.mode),
        credit_account: %{
          account_type: "yagye_float",
          normal_balance: "debit",
          scope_type: "platform",
          scope_id: nil,
          currency: payout.currency,
          mode: payout.mode,
          allows_negative: false
        },
        amount: payout.amount,
        debit_merchant_id: payout.merchant_id,
        credit_merchant_id: payout.merchant_id
      })
    end
  end

  @doc """
  Posts the "payout_reversed" entry when a committed payout fails or is returned
  by the bank/MoMo rail after funds were already moved into `payout_transit`.

  If the payout failed before `payout_committed` was ever posted (e.g. during
  `scheduled` or `validating`), returns `{:ok, :not_committed}` without writing
  any ledger entry.

  Debit  : payout_transit   — clear the in-flight transit balance (liability ↓)
  Credit : merchant_payable — restore the funds to the merchant's payable balance (liability ↑)
  """
  def post_payout_reversed(%Payout{} = payout) do
    OpenTelemetry.Tracer.with_span "ledger.post_payout_reversed" do
      case Repo.get_by(Entry,
             source_type: "payout",
             source_id: payout.id,
             entry_type: "payout_committed"
           ) do
        nil ->
          {:ok, :not_committed}

        committed_entry ->
          post_double_entry(%{
            entry: %{
              mode: payout.mode,
              currency: payout.currency,
              entry_type: "payout_reversed",
              source_type: "payout",
              source_id: payout.id,
              reverses_entry_id: committed_entry.id,
              description: "Payout reversed: #{payout.public_id}",
              correlation_id: payout.public_id
            },
            debit_account: payout_transit_spec(payout.merchant_id, payout.currency, payout.mode),
            credit_account:
              merchant_payable_spec(payout.merchant_id, payout.currency, payout.mode),
            amount: payout.amount,
            debit_merchant_id: payout.merchant_id,
            credit_merchant_id: payout.merchant_id
          })
      end
    end
  end

  @doc """
  Posts the "reserve_held" entry when a reserve hold is created on payment success.

  Debit  : merchant_payable  — reduce what we immediately owe the merchant
  Credit : merchant_reserve  — funds held under reserve policy
  """
  def post_reserve_hold(%Payment{} = payment, %ReserveHold{} = hold) do
    OpenTelemetry.Tracer.with_span "ledger.post_reserve_hold" do
      post_double_entry(%{
        entry: %{
          mode: hold.mode,
          currency: hold.currency,
          entry_type: "reserve_held",
          source_type: "reserve_hold",
          source_id: hold.id,
          description: "Reserve held for payment #{hold.payment_id}",
          correlation_id: hold.payment_id
        },
        debit_account: merchant_payable_spec(payment.merchant_id, hold.currency, hold.mode),
        credit_account: merchant_reserve_spec(payment.merchant_id, hold.currency, hold.mode),
        amount: hold.amount,
        debit_merchant_id: payment.merchant_id,
        credit_merchant_id: payment.merchant_id
      })
    end
  end

  @doc """
  Posts the "reserve_released" entry when a hold's release_at date is reached.

  Debit  : merchant_reserve  — reduce the reserve balance
  Credit : merchant_payable  — restore owed funds to merchant
  """
  def post_reserve_release(%ReserveHold{} = hold) do
    OpenTelemetry.Tracer.with_span "ledger.post_reserve_release" do
      post_double_entry(%{
        entry: %{
          mode: hold.mode,
          currency: hold.currency,
          entry_type: "reserve_released",
          source_type: "reserve_hold",
          source_id: hold.id,
          description: "Reserve released for payment #{hold.payment_id}",
          correlation_id: hold.payment_id
        },
        debit_account: merchant_reserve_spec(hold.merchant_id, hold.currency, hold.mode),
        credit_account: merchant_payable_spec(hold.merchant_id, hold.currency, hold.mode),
        amount: hold.amount,
        debit_merchant_id: hold.merchant_id,
        credit_merchant_id: hold.merchant_id
      })
    end
  end

  @doc """
  Posts the "reserve_drawn" entry when a hold is consumed to cover a chargeback.

  Debit  : merchant_reserve    — reduce the reserve balance
  Credit : reserve_recovery    — Yagye platform recovers funds (platform-scoped)
  """
  def post_reserve_draw(%ReserveHold{} = hold) do
    OpenTelemetry.Tracer.with_span "ledger.post_reserve_draw" do
      post_double_entry(%{
        entry: %{
          mode: hold.mode,
          currency: hold.currency,
          entry_type: "reserve_drawn",
          source_type: "reserve_hold",
          source_id: hold.id,
          description: "Reserve drawn for chargeback on payment #{hold.payment_id}",
          correlation_id: hold.payment_id
        },
        debit_account: merchant_reserve_spec(hold.merchant_id, hold.currency, hold.mode),
        credit_account: %{
          account_type: "reserve_recovery",
          normal_balance: "credit",
          scope_type: "platform",
          scope_id: nil,
          currency: hold.currency,
          mode: hold.mode,
          allows_negative: false
        },
        amount: hold.amount,
        debit_merchant_id: hold.merchant_id,
        credit_merchant_id: hold.merchant_id
      })
    end
  end

  @doc """
  Posts the "escrow_hold" journal entry when a payment is placed in escrow.

  Debit  : settlement_pending — funds owed by provider (asset ↑)
  Credit : escrow_held        — merchant funds held in trust (liability ↑)
  """
  def post_escrow_hold(%Payment{} = payment, %PaymentAttempt{} = attempt, hold_id) do
    OpenTelemetry.Tracer.with_span "ledger.post_escrow_hold" do
      post_double_entry(%{
        entry: %{
          mode: payment.mode,
          currency: payment.currency,
          entry_type: "escrow_hold",
          source_type: "escrow_hold",
          source_id: hold_id,
          description: "Escrow hold created for #{payment.public_id}",
          correlation_id: payment.public_id
        },
        debit_account:
          provider_settlement_pending_spec(attempt.provider_id, payment.currency, payment.mode),
        credit_account: escrow_held_spec(payment.merchant_id, payment.currency, payment.mode),
        amount: payment.amount,
        debit_merchant_id: payment.merchant_id,
        credit_merchant_id: payment.merchant_id
      })
    end
  end

  @doc """
  Posts the "escrow_release" journal entry when escrow releases to the merchant.

  Debit  : escrow_held      — release funds from trust (liability ↓)
  Credit : merchant_payable — funds now payable to merchant (liability ↑)
  """
  def post_escrow_release(%Payment{} = payment, hold_id) do
    OpenTelemetry.Tracer.with_span "ledger.post_escrow_release" do
      post_double_entry(%{
        entry: %{
          mode: payment.mode,
          currency: payment.currency,
          entry_type: "escrow_release",
          source_type: "escrow_hold",
          source_id: hold_id,
          description: "Escrow released for #{payment.public_id}",
          correlation_id: payment.public_id
        },
        debit_account: escrow_held_spec(payment.merchant_id, payment.currency, payment.mode),
        credit_account:
          merchant_payable_spec(payment.merchant_id, payment.currency, payment.mode),
        amount: payment.amount,
        debit_merchant_id: payment.merchant_id,
        credit_merchant_id: payment.merchant_id
      })
    end
  end

  @doc """
  Posts the "escrow_refund" journal entry when escrow refunds to the buyer (dispute lost).

  Debit  : escrow_held        — release from trust (liability ↓)
  Credit : settlement_pending — reduce what provider owes us (asset ↓)
  """
  def post_escrow_refund(%Payment{} = payment, %PaymentAttempt{} = attempt, hold_id) do
    OpenTelemetry.Tracer.with_span "ledger.post_escrow_refund" do
      post_double_entry(%{
        entry: %{
          mode: payment.mode,
          currency: payment.currency,
          entry_type: "escrow_refund",
          source_type: "escrow_hold",
          source_id: hold_id,
          description: "Escrow refunded for #{payment.public_id}",
          correlation_id: payment.public_id
        },
        debit_account: escrow_held_spec(payment.merchant_id, payment.currency, payment.mode),
        credit_account:
          provider_settlement_pending_spec(attempt.provider_id, payment.currency, payment.mode),
        amount: payment.amount,
        debit_merchant_id: payment.merchant_id,
        credit_merchant_id: payment.merchant_id
      })
    end
  end

  @doc """
  Posts a "split_distributed" entry for each split record leg.

  Called per split record (one call per leg) by SplitDistributorWorker.

  Debit  : merchant_payable — reduce what we owe the merchant by the split amount
  Credit : merchant_payable — record the split obligation to the sub-merchant/leg
  """
  def post_split_distribution(%Payment{} = payment, split_record_id, amount, sub_merchant_id) do
    OpenTelemetry.Tracer.with_span "ledger.post_split_distribution" do
      post_double_entry(%{
        entry: %{
          mode: payment.mode,
          currency: payment.currency,
          entry_type: "split_distributed",
          source_type: "split_record",
          source_id: split_record_id,
          description: "Split distributed for #{payment.public_id}",
          correlation_id: payment.public_id
        },
        debit_account: merchant_payable_spec(payment.merchant_id, payment.currency, payment.mode),
        credit_account: merchant_payable_spec(sub_merchant_id, payment.currency, payment.mode),
        amount: amount,
        debit_merchant_id: payment.merchant_id,
        credit_merchant_id: sub_merchant_id
      })
    end
  end

  # ── Ledger Integrity & Transit Watchdog Queries ──────────────────────────────

  @doc """
  Verifies all core ledger invariants and checks for stuck temporary/transit
  balances past `stuck_hours` (defaults to 48 hours).

  Returns a map containing:
    - `unbalanced_entries`: entries whose debit postings do not equal credit postings
    - `balance_drifts`: accounts where `ledger_balances.balance` differs from `SUM(ledger_postings)`
    - `negative_violations`: accounts with `allows_negative == false` whose balance has the wrong sign
    - `stuck_transit_accounts`: `payout_transit` or `settlement_approved` accounts with a non-zero balance older than `stuck_hours`
  """
  def verify_integrity(opts \\ []) do
    stuck_hours = Keyword.get(opts, :stuck_hours, 48)
    cutoff = DateTime.add(DateTime.utc_now(), -stuck_hours * 3600, :second)

    %{
      unbalanced_entries: find_unbalanced_entries(),
      balance_drifts: find_balance_drifts(),
      negative_violations: find_negative_balance_violations(),
      stuck_transit_accounts: find_stuck_transit_accounts(cutoff)
    }
  end

  defp find_unbalanced_entries do
    from(p in Posting,
      group_by: p.entry_id,
      having:
        sum(fragment("CASE WHEN ? = 'debit' THEN ? ELSE -? END", p.direction, p.amount, p.amount)) !=
          0,
      select: %{
        entry_id: p.entry_id,
        net_delta:
          sum(
            fragment("CASE WHEN ? = 'debit' THEN ? ELSE -? END", p.direction, p.amount, p.amount)
          )
      }
    )
    |> Repo.all()
  end

  defp find_balance_drifts do
    computed =
      from(p in Posting,
        group_by: p.account_id,
        select: %{
          account_id: p.account_id,
          expected_balance:
            sum(
              fragment(
                "CASE WHEN ? = 'debit' THEN ? ELSE -? END",
                p.direction,
                p.amount,
                p.amount
              )
            )
        }
      )

    from(b in Balance,
      join: a in Account,
      on: a.id == b.account_id,
      left_join: c in subquery(computed),
      on: c.account_id == b.account_id,
      where: b.balance != coalesce(c.expected_balance, 0),
      select: %{
        account_id: a.id,
        account_code: a.code,
        cached_balance: b.balance,
        computed_balance: coalesce(c.expected_balance, 0),
        drift: b.balance - coalesce(c.expected_balance, 0)
      }
    )
    |> Repo.all()
  end

  defp find_negative_balance_violations do
    from(a in Account,
      join: b in Balance,
      on: b.account_id == a.id,
      where: a.allows_negative == false,
      where:
        (a.normal_balance == "credit" and b.balance > 0) or
          (a.normal_balance == "debit" and b.balance < 0),
      select: %{
        account_id: a.id,
        account_code: a.code,
        account_type: a.account_type,
        normal_balance: a.normal_balance,
        raw_balance: b.balance
      }
    )
    |> Repo.all()
  end

  defp find_stuck_transit_accounts(cutoff) do
    from(a in Account,
      join: b in Balance,
      on: b.account_id == a.id,
      where: a.account_type in ["payout_transit", "settlement_approved"],
      where: b.balance != 0 and b.updated_at < ^cutoff,
      select: %{
        account_id: a.id,
        account_code: a.code,
        account_type: a.account_type,
        raw_balance: b.balance,
        updated_at: b.updated_at
      }
    )
    |> Repo.all()
  end

  # ── Account Specification Builders (DRY) ─────────────────────────────────────

  defp merchant_payable_spec(merchant_id, currency, mode) do
    %{
      account_type: "merchant_payable",
      normal_balance: "credit",
      scope_type: "merchant",
      scope_id: merchant_id,
      currency: currency,
      mode: mode,
      allows_negative: false
    }
  end

  defp provider_settlement_pending_spec(provider_id, currency, mode) do
    %{
      account_type: "settlement_pending",
      normal_balance: "debit",
      scope_type: "provider",
      scope_id: provider_id,
      currency: currency,
      mode: mode,
      allows_negative: false
    }
  end

  defp settlement_approved_spec(merchant_id, currency, mode) do
    %{
      account_type: "settlement_approved",
      normal_balance: "credit",
      scope_type: "merchant",
      scope_id: merchant_id,
      currency: currency,
      mode: mode,
      allows_negative: false
    }
  end

  defp payout_transit_spec(merchant_id, currency, mode) do
    %{
      account_type: "payout_transit",
      normal_balance: "credit",
      scope_type: "merchant",
      scope_id: merchant_id,
      currency: currency,
      mode: mode,
      allows_negative: false
    }
  end

  defp merchant_reserve_spec(merchant_id, currency, mode) do
    %{
      account_type: "merchant_reserve",
      normal_balance: "credit",
      scope_type: "merchant",
      scope_id: merchant_id,
      currency: currency,
      mode: mode,
      allows_negative: false
    }
  end

  defp escrow_held_spec(merchant_id, currency, mode) do
    %{
      account_type: "escrow_held",
      normal_balance: "credit",
      scope_type: "merchant",
      scope_id: merchant_id,
      currency: currency,
      mode: mode,
      allows_negative: false
    }
  end

  defp processing_revenue_spec(currency, mode) do
    %{
      account_type: "processing_revenue",
      normal_balance: "credit",
      scope_type: "platform",
      scope_id: nil,
      currency: currency,
      mode: mode,
      allows_negative: false
    }
  end

  # ── Shared Idempotent Double-Entry Engine ────────────────────────────────────

  defp post_double_entry(%{
         entry: entry_attrs,
         debit_account: debit_spec,
         credit_account: credit_spec,
         amount: amount,
         debit_merchant_id: debit_mid,
         credit_merchant_id: credit_mid
       }) do
    with {:ok, debit_account} <- get_or_create_account(debit_spec),
         {:ok, credit_account} <- get_or_create_account(credit_spec),
         {status, entry} <- find_or_create_entry(entry_attrs) do
      case status do
        :existing ->
          {:ok, entry}

        :new ->
          post_entry_postings(entry, debit_account, credit_account, amount, debit_mid, credit_mid)
      end
    end
  end

  defp find_or_create_entry(attrs) do
    now = DateTime.utc_now()

    full_attrs =
      attrs
      |> Map.put_new(:effective_at, now)
      |> Map.put_new(:recorded_at, now)

    Entry.changeset(%Entry{}, full_attrs)
    |> Repo.insert(
      on_conflict: :nothing,
      conflict_target: [:source_type, :source_id, :entry_type]
    )
    |> case do
      {:ok, _} ->
        entry =
          Repo.get_by!(Entry,
            source_type: full_attrs.source_type,
            source_id: full_attrs.source_id,
            entry_type: full_attrs.entry_type
          )

        has_postings? =
          Repo.exists?(from p in Posting, where: p.entry_id == ^entry.id)

        if has_postings? do
          {:existing, entry}
        else
          {:new, entry}
        end

      {:error, _} = err ->
        err
    end
  end

  defp post_entry_postings(entry, debit_account, credit_account, amount, debit_mid, credit_mid) do
    with {:ok, debit} <- insert_posting(entry, debit_account, "debit", amount, debit_mid),
         {:ok, credit} <- insert_posting(entry, credit_account, "credit", amount, credit_mid) do
      apply_balance(debit_account.id, amount, :debit, debit.id)
      apply_balance(credit_account.id, amount, :credit, credit.id)
      {:ok, entry}
    end
  end

  defp entry_posting_amount(entry_id) do
    Repo.one(
      from p in Posting,
        where: p.entry_id == ^entry_id and p.direction == "debit",
        limit: 1,
        select: p.amount
    )
  end

  defp batch_ledger_amount(%SettlementBatch{net_amount: net, gross_amount: gross}) do
    if is_integer(net) and net > 0, do: net, else: gross
  end

  defp get_or_create_account(attrs) do
    code = build_account_code(attrs)
    attrs = Map.put(attrs, :code, code)

    # Uniq.UUID generates IDs client-side, so the returned struct always has a
    # non-nil id even when ON CONFLICT DO NOTHING skips the insert. We can't use
    # {:ok, %Account{id: nil}} to detect conflicts — always fetch from DB instead.
    case Repo.insert(Account.changeset(%Account{}, attrs),
           on_conflict: :nothing,
           conflict_target: :code
         ) do
      {:ok, _} ->
        {:ok, Repo.get_by!(Account, code: code)}

      {:error, _} = err ->
        err
    end
  end

  defp insert_posting(%Entry{} = entry, %Account{} = account, direction, amount, merchant_id) do
    Posting.changeset(%Posting{}, %{
      entry_id: entry.id,
      account_id: account.id,
      direction: direction,
      amount: amount,
      currency: account.currency,
      merchant_id: merchant_id
    })
    |> Repo.insert()
  end

  # SELECT FOR UPDATE locks the balance row before applying the delta.
  # This prevents concurrent payments for the same account from producing incorrect balances.
  # If no balance row exists yet, INSERT the first one.
  defp apply_balance(account_id, amount, direction, posting_id) do
    delta = if direction == :debit, do: amount, else: -amount
    now = DateTime.utc_now()

    existing =
      from(b in "ledger_balances",
        where: b.account_id == type(^account_id, :binary_id),
        lock: "FOR UPDATE",
        select: b.balance
      )
      |> Repo.one()

    case existing do
      nil ->
        Repo.insert_all("ledger_balances", [
          %{
            account_id: Ecto.UUID.dump!(account_id),
            balance: delta,
            last_posting_id: posting_id,
            updated_at: now
          }
        ])

      _ ->
        Repo.update_all(
          from(b in "ledger_balances",
            where: b.account_id == type(^account_id, :binary_id)
          ),
          inc: [balance: delta],
          set: [last_posting_id: posting_id, updated_at: now]
        )
    end
  end

  defp build_account_code(%{account_type: type, scope_id: nil, currency: currency, mode: mode}) do
    "#{type}:platform:#{currency}:#{mode}"
  end

  defp build_account_code(%{
         account_type: type,
         scope_id: scope_id,
         currency: currency,
         mode: mode
       }) do
    "#{type}:#{scope_id}:#{currency}:#{mode}"
  end
end
