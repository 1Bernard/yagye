defmodule YagyeCore.Disputes.DisputesTest do
  use YagyeCore.DataCase, async: true

  alias YagyeCore.CheckoutSessions
  alias YagyeCore.Disputes
  alias YagyeCore.Fixtures
  alias YagyeCore.Outbox.Schemas.OutboxMessage
  alias YagyeCore.Payments.Schemas.PaymentAttempt
  alias YagyeCore.Pricing.Schemas.FeeRecord
  alias YagyeCore.Repo

  setup do
    merchant = Fixtures.approved_merchant_fixture()
    {:ok, merchant: merchant}
  end

  describe "create_dispute/2" do
    test "opens dispute and transitions payment to disputed", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant)

      {:ok, {dispute, payment}} =
        Disputes.create_dispute(payment, %{
          network: "MTN",
          reason: "fraud",
          amount: payment.amount
        })

      assert dispute.stage == "opened"
      assert dispute.payment_id == payment.id
      assert dispute.merchant_id == merchant.id
      assert String.starts_with?(dispute.public_id, "dsp_")
      assert payment.state == "disputed"
    end

    test "rejects dispute on non-succeeded payment", %{merchant: merchant} do
      payment = Fixtures.payment_fixture(merchant)

      assert {:error, {:not_disputable, "created"}} =
               Disputes.create_dispute(payment, %{
                 network: "VISA",
                 reason: "fraud",
                 amount: 5_000
               })
    end
  end

  describe "resolve_dispute/2" do
    test "won outcome transitions payment back to succeeded", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant)
      {:ok, {dispute, _}} = Disputes.create_dispute(payment, dispute_attrs(payment))

      {:ok, {dispute, payment}} = Disputes.resolve_dispute(dispute, :won)

      assert dispute.stage == "resolved"
      assert dispute.outcome == "won"
      assert payment.state == "succeeded"
    end

    test "lost outcome transitions payment to chargebacked", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant)
      {:ok, {dispute, _}} = Disputes.create_dispute(payment, dispute_attrs(payment))

      {:ok, {dispute, payment}} = Disputes.resolve_dispute(dispute, :lost)

      assert dispute.outcome == "lost"
      assert payment.state == "chargebacked"
    end

    test "cannot resolve an already-resolved dispute", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant)
      {:ok, {dispute, _}} = Disputes.create_dispute(payment, dispute_attrs(payment))
      {:ok, _} = Disputes.resolve_dispute(dispute, :won)

      # Fetch the now-resolved dispute
      {:ok, resolved} = Disputes.get_dispute(dispute.public_id)
      assert {:error, :already_resolved} = Disputes.resolve_dispute(resolved, :lost)
    end

    test "won outcome clears settlement_batch_id so payment is eligible for re-sweep", %{
      merchant: merchant
    } do
      {payment, batch} = payment_in_batch(merchant)
      assert payment.settlement_batch_id == batch.id

      {:ok, {dispute, _}} = Disputes.create_dispute(payment, dispute_attrs(payment))
      {:ok, {_dispute, resolved_payment}} = Disputes.resolve_dispute(dispute, :won)

      # Reload from DB — transitioned_payment in Multi result predates the clear step.
      assert is_nil(Repo.reload!(resolved_payment).settlement_batch_id)
    end

    test "lost outcome with no reserve hold emits dispute.chargeback_uncovered outbox event", %{
      merchant: merchant
    } do
      payment = Fixtures.succeeded_payment_fixture(merchant)
      {:ok, {dispute, _}} = Disputes.create_dispute(payment, dispute_attrs(payment))

      {:ok, _} = Disputes.resolve_dispute(dispute, :lost)

      uncovered =
        Repo.one(
          from m in OutboxMessage, where: m.event_type == "dispute.chargeback_uncovered", limit: 1
        )

      assert uncovered != nil
      assert uncovered.mode == payment.mode
    end

    test "lost outcome WITH reserve hold draws the hold and does not emit chargeback_uncovered",
         %{merchant: merchant} do
      {:ok, _} =
        YagyeCore.Reserves.system_create_policy(merchant.id, %{
          mode: "live",
          kind: "rolling",
          currency: "GHS",
          percentage_bps: 1_000,
          hold_days: 60
        })

      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 10_000, mode: "live"})
      {:ok, _hold} = YagyeCore.Reserves.create_hold(payment)
      {:ok, {dispute, _}} = Disputes.create_dispute(payment, dispute_attrs(payment))

      {:ok, _} = Disputes.resolve_dispute(dispute, :lost)

      count =
        Repo.aggregate(
          from(m in OutboxMessage, where: m.event_type == "dispute.chargeback_uncovered"),
          :count
        )

      assert count == 0

      holds = YagyeCore.Reserves.holds_for_payment(payment.id)
      assert Enum.any?(holds, &(&1.state == "drawn"))
    end

    test "won outcome does not emit chargeback_uncovered outbox event", %{merchant: merchant} do
      {payment, _batch} = payment_in_batch(merchant)

      {:ok, {dispute, _}} = Disputes.create_dispute(payment, dispute_attrs(payment))
      {:ok, _} = Disputes.resolve_dispute(dispute, :won)

      count =
        Repo.aggregate(
          from(m in OutboxMessage, where: m.event_type == "dispute.chargeback_uncovered"),
          :count
        )

      assert count == 0
    end
  end

  describe "create_refund/2 — no dispute" do
    test "refunds a succeeded payment and transitions to refunded", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant)

      {:ok, {refund, payment}} =
        Disputes.create_refund(payment, %{amount: payment.amount, reason: "customer_request"})

      assert refund.state == "requested"
      assert refund.amount == payment.amount
      assert String.starts_with?(refund.public_id, "ref_")
      assert refund.dispute_id == nil
      assert payment.state == "refunded"
    end

    test "partial refund is accepted", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 10_000})

      {:ok, {refund, payment}} =
        Disputes.create_refund(payment, %{amount: 5_000, reason: "duplicate"})

      assert refund.amount == 5_000
      assert payment.state == "partially_refunded"
    end

    test "rejects refund amount exceeding original", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 10_000})

      assert {:error, :amount_exceeds_original} =
               Disputes.create_refund(payment, %{amount: 10_001, reason: "duplicate"})
    end

    test "rejects refund on non-refundable state", %{merchant: merchant} do
      payment = Fixtures.payment_fixture(merchant)

      assert {:error, {:not_refundable, "created"}} =
               Disputes.create_refund(payment, %{amount: 5_000, reason: "duplicate"})
    end

    test "refunding a fee-bearing payment reverses both payment_settled and fee_deduction in ledger",
         %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 10_000})
      provider = Fixtures.simulator_provider_fixture()

      attempt =
        Repo.insert!(
          PaymentAttempt.changeset(
            %PaymentAttempt{},
            %{
              payment_id: payment.id,
              provider_id: provider.id,
              attempt_number: 1,
              state: "succeeded",
              provider_reference: "chg_fee_#{System.unique_integer([:positive])}",
              idempotency_token: Uniq.UUID.uuid7()
            }
          )
        )

      {:ok, _} = YagyeCore.Ledger.post_payment_settled(payment, attempt)

      fee_record =
        Repo.insert!(
          FeeRecord.record_changeset(
            %FeeRecord{},
            %{
              source_type: "payment_attempt",
              source_id: attempt.id,
              merchant_id: merchant.id,
              mode: payment.mode,
              party: "platform",
              fee_kind: "psp_margin",
              amount: 200,
              currency: payment.currency,
              computation: %{"gross_amount" => 10_000, "applied_fee" => 200}
            }
          )
        )

      {:ok, _} = YagyeCore.Ledger.post_fee_deduction(payment, fee_record)

      # Merchant payable is 10_000 - 200 = 9_800 before refund
      assert {:ok, 9_800} =
               YagyeCore.Ledger.merchant_payable_balance(
                 merchant.id,
                 payment.currency,
                 payment.mode
               )

      assert {:ok, {_refund, refunded_payment}} =
               Disputes.create_refund(payment, %{amount: 10_000, reason: "requested_by_merchant"})

      assert refunded_payment.state == "refunded"

      # After full refund + fee reversal, merchant payable returns to exactly 0 (not -200!)
      assert {:ok, 0} =
               YagyeCore.Ledger.merchant_payable_balance(
                 merchant.id,
                 payment.currency,
                 payment.mode
               )
    end
  end

  describe "create_refund/2 — retracts open dispute" do
    test "refund on disputed payment retracts the dispute", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant)
      {:ok, {dispute, payment}} = Disputes.create_dispute(payment, dispute_attrs(payment))

      {:ok, {refund, payment}} =
        Disputes.create_refund(payment, %{amount: payment.amount})

      assert payment.state == "refunded"
      assert refund.dispute_id == dispute.id
      assert refund.reason == "dispute_retracted"

      {:ok, resolved_dispute} = Disputes.get_dispute(dispute.public_id)
      assert resolved_dispute.stage == "resolved"
      assert resolved_dispute.outcome == "retracted"
    end
  end

  describe "get_dispute/1 and get_refund/1" do
    test "returns dispute by public_id", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant)
      {:ok, {dispute, _}} = Disputes.create_dispute(payment, dispute_attrs(payment))

      assert {:ok, found} = Disputes.get_dispute(dispute.public_id)
      assert found.id == dispute.id
    end

    test "returns not_found for unknown public_id" do
      assert {:error, :not_found} = Disputes.get_dispute("dsp_doesnotexist")
    end

    test "returns refund by public_id", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant)

      {:ok, {refund, _}} =
        Disputes.create_refund(payment, %{amount: payment.amount, reason: "fraudulent"})

      assert {:ok, found} = Disputes.get_refund(refund.public_id)
      assert found.id == refund.id
    end
  end

  describe "create_refund/2 — refund window" do
    test "rejects refund when payment is older than refund_window_days", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant)

      # Set a short 30-day window
      CheckoutSessions.update_checkout_config(merchant.id, %{
        refund_window_days: 30,
        display_name: "Test",
        default_locale: "en"
      })

      # Back-date the payment 31 days — outside the window
      old_ts = DateTime.add(DateTime.utc_now(), -31 * 24 * 3600, :second)
      Ecto.Changeset.change(payment, inserted_at: old_ts) |> Repo.update!()
      payment = Repo.reload!(payment)

      assert {:error, :window_expired} =
               Disputes.create_refund(payment, %{
                 amount: payment.amount,
                 reason: "customer_request"
               })
    end

    test "allows refund within the refund window", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant)

      CheckoutSessions.update_checkout_config(merchant.id, %{
        refund_window_days: 30,
        display_name: "Test",
        default_locale: "en"
      })

      # Payment is recent — within the 30-day window
      assert {:ok, {refund, _}} =
               Disputes.create_refund(payment, %{
                 amount: payment.amount,
                 reason: "customer_request"
               })

      assert refund.state == "requested"
    end
  end

  describe "create_refund/2 — partial refunds disabled" do
    test "rejects partial refund when partial_refunds_enabled is false", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 10_000})

      CheckoutSessions.update_checkout_config(merchant.id, %{
        partial_refunds_enabled: false,
        display_name: "Test",
        default_locale: "en"
      })

      assert {:error, :partial_refunds_disabled} =
               Disputes.create_refund(payment, %{amount: 5_000, reason: "duplicate"})
    end

    test "allows full refund even when partial_refunds_enabled is false", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 10_000})

      CheckoutSessions.update_checkout_config(merchant.id, %{
        partial_refunds_enabled: false,
        display_name: "Test",
        default_locale: "en"
      })

      assert {:ok, {refund, _payment}} =
               Disputes.create_refund(payment, %{amount: 10_000, reason: "customer_request"})

      assert refund.state == "requested"
    end
  end

  describe "create_refund/2 — requires_approval_above_pesewas" do
    test "creates refund in pending_approval state when amount >= threshold", %{
      merchant: merchant
    } do
      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 50_000})

      CheckoutSessions.update_checkout_config(merchant.id, %{
        requires_approval_above_pesewas: 10_000,
        display_name: "Test",
        default_locale: "en"
      })

      assert {:ok, {refund, untouched_payment}} =
               Disputes.create_refund(payment, %{amount: 50_000, reason: "customer_request"})

      assert refund.state == "pending_approval"
      assert untouched_payment.state == "succeeded"
      assert Repo.reload!(payment).refunded_amount == 0
    end

    test "creates refund in requested state when amount < threshold", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 50_000})

      CheckoutSessions.update_checkout_config(merchant.id, %{
        requires_approval_above_pesewas: 100_000,
        display_name: "Test",
        default_locale: "en"
      })

      assert {:ok, {refund, _}} =
               Disputes.create_refund(payment, %{amount: 50_000, reason: "customer_request"})

      assert refund.state == "requested"
    end

    test "no threshold (nil): always creates refund in requested state", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 50_000})

      # No checkout config set — nil threshold means no approval required
      assert {:ok, {refund, _}} =
               Disputes.create_refund(payment, %{amount: 50_000, reason: "customer_request"})

      assert refund.state == "requested"
    end
  end

  describe "approve_refund/2" do
    test "transitions pending_approval refund to requested state", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 50_000})

      CheckoutSessions.update_checkout_config(merchant.id, %{
        requires_approval_above_pesewas: 10_000,
        display_name: "Test",
        default_locale: "en"
      })

      {:ok, {refund, _}} =
        Disputes.create_refund(payment, %{amount: 50_000, reason: "customer_request"})

      assert refund.state == "pending_approval"

      # approve_changeset → "approved", then dispatch_changeset → "requested"
      # The Multi returns the :refund step result ("approved"); reload to get final state.
      assert {:ok, approved} = Disputes.approve_refund(refund, "ops_001")
      reloaded = Repo.reload!(approved)
      assert reloaded.state == "requested"

      reloaded_payment = Repo.reload!(payment)
      assert reloaded_payment.state == "refunded"
      assert reloaded_payment.refunded_amount == 50_000
    end

    test "rejects approval of a refund not in pending_approval", %{merchant: merchant} do
      payment = Fixtures.succeeded_payment_fixture(merchant)

      {:ok, {refund, _}} =
        Disputes.create_refund(payment, %{amount: payment.amount, reason: "customer_request"})

      assert refund.state == "requested"
      assert {:error, {:not_approvable, "requested"}} = Disputes.approve_refund(refund, "ops_001")
    end
  end

  # ── Helpers ──────────────────────────────────────────────────────────────────

  defp dispute_attrs(payment) do
    %{network: "MTN", reason: "fraud", amount: payment.amount}
  end

  # Creates a succeeded payment that has been swept into a settlement batch so
  # settlement_batch_id is non-nil — mirrors the BankDispatchWorker test helper.
  defp payment_in_batch(merchant) do
    provider = Fixtures.simulator_provider_fixture()
    payment = Fixtures.succeeded_payment_fixture(merchant)

    Repo.insert!(
      PaymentAttempt.changeset(%PaymentAttempt{}, %{
        payment_id: payment.id,
        provider_id: provider.id,
        attempt_number: 1,
        state: "succeeded",
        provider_reference: "chg_batch_#{System.unique_integer([:positive])}",
        idempotency_token: Uniq.UUID.uuid7()
      })
    )

    {:ok, batch} =
      YagyeCore.Settlement.create_batch(merchant.id, provider.id, payment.currency, payment.mode)

    {Repo.reload!(payment), batch}
  end
end
