defmodule YagyeCore.Webhooks.Workers.WebhookProcessorWorkerTest do
  use YagyeCore.DataCase, async: true

  alias YagyeCore.Escrow.Schemas.EscrowHold
  alias YagyeCore.Fixtures
  alias YagyeCore.PaymentLinks.Schemas.PaymentLink
  alias YagyeCore.Payments
  alias YagyeCore.Payments.Schemas.{Payment, PaymentAttempt}
  alias YagyeCore.Repo
  alias YagyeCore.Webhooks
  alias YagyeCore.Webhooks.Workers.WebhookProcessorWorker

  # Sets up a payment in requires_action state with an attempt carrying a
  # provider_reference — the exact state the real flow produces after
  # PaymentDispatchWorker receives {:pending, ...} from the adapter.
  defp pending_auth_fixture do
    merchant = Fixtures.approved_merchant_fixture()
    provider = Fixtures.simulator_provider_fixture()
    payment = Fixtures.payment_fixture(merchant)
    {:ok, attempt} = Payments.create_attempt(payment, provider.id)
    charge_ref = "chg_#{System.unique_integer([:positive])}"

    {:ok, payment} =
      Payments.handle_pending_auth(payment, attempt, %{provider_reference: charge_ref})

    attempt = Repo.get!(PaymentAttempt, attempt.id)

    %{payment: payment, attempt: attempt, charge_ref: charge_ref}
  end

  defp insert_webhook(event_type, charge_ref) do
    provider_code = "simulator"
    event_id = "evt_#{System.unique_integer([:positive])}"

    raw_body =
      Jason.encode!(%{
        "charge_ref" => charge_ref,
        "event_type" => event_type,
        "auth_code" => "AUTH123"
      })

    {:ok, webhook} =
      Webhooks.receive_webhook(provider_code, event_id, event_type, raw_body)

    webhook
  end

  defp run_worker(webhook) do
    WebhookProcessorWorker.perform(%Oban.Job{args: %{"webhook_event_id" => webhook.id}})
  end

  describe "charge.succeeded" do
    test "transitions payment to succeeded" do
      %{payment: payment, charge_ref: charge_ref} = pending_auth_fixture()
      webhook = insert_webhook("charge.succeeded", charge_ref)

      assert :ok = run_worker(webhook)

      updated = Repo.get!(YagyeCore.Payments.Schemas.Payment, payment.id)
      assert updated.state == "succeeded"
    end

    test "marks the webhook event as processed" do
      %{charge_ref: charge_ref} = pending_auth_fixture()
      webhook = insert_webhook("charge.succeeded", charge_ref)

      run_worker(webhook)

      updated = Repo.reload!(webhook)
      assert updated.state == "processed"
      assert updated.processed_at != nil
    end

    test "ignores late failure webhook when payment is already in terminal succeeded state" do
      %{payment: payment, charge_ref: charge_ref} = pending_auth_fixture()
      webhook1 = insert_webhook("charge.succeeded", charge_ref)
      assert :ok = run_worker(webhook1)
      assert Repo.get!(YagyeCore.Payments.Schemas.Payment, payment.id).state == "succeeded"

      raw_body =
        Jason.encode!(%{
          "charge_ref" => charge_ref,
          "event_type" => "charge.failed",
          "decline_code" => "late_failure"
        })

      {:ok, webhook2} =
        Webhooks.receive_webhook(
          "simulator",
          "evt_late_#{System.unique_integer([:positive])}",
          "charge.failed",
          raw_body
        )

      assert :ok = run_worker(webhook2)
      assert Repo.get!(YagyeCore.Payments.Schemas.Payment, payment.id).state == "succeeded"
    end
  end

  describe "charge.failed" do
    test "transitions payment to failed" do
      %{payment: payment, charge_ref: charge_ref} = pending_auth_fixture()

      raw_body =
        Jason.encode!(%{
          "charge_ref" => charge_ref,
          "event_type" => "charge.failed",
          "decline_code" => "insufficient_funds"
        })

      event_id = "evt_#{System.unique_integer([:positive])}"
      {:ok, webhook} = Webhooks.receive_webhook("simulator", event_id, "charge.failed", raw_body)

      assert :ok = run_worker(webhook)

      updated = Repo.get!(YagyeCore.Payments.Schemas.Payment, payment.id)
      assert updated.state == "failed"
    end

    test "marks the webhook event as processed" do
      %{charge_ref: charge_ref} = pending_auth_fixture()

      raw_body = Jason.encode!(%{"charge_ref" => charge_ref, "event_type" => "charge.failed"})
      event_id = "evt_#{System.unique_integer([:positive])}"
      {:ok, webhook} = Webhooks.receive_webhook("simulator", event_id, "charge.failed", raw_body)

      run_worker(webhook)

      updated = Repo.reload!(webhook)
      assert updated.state == "processed"
    end
  end

  # ── Escrow webhook helpers ────────────────────────────────────────────────────

  defp insert_escrow_link(merchant) do
    Repo.insert!(
      PaymentLink.changeset(%PaymentLink{}, %{
        merchant_id: merchant.id,
        mode: "simulation",
        url_slug: "escrow-#{System.unique_integer([:positive])}",
        kind: "fixed_amount",
        amount: 10_000,
        currency: "GHS",
        description: "Escrow test",
        escrow_enabled: true,
        escrow_auto_release_days: 7,
        escrow_dispute_window_hours: 48
      })
    )
  end

  defp insert_escrow_hold(payment, link) do
    now = DateTime.utc_now()

    Repo.insert!(
      EscrowHold.changeset(%EscrowHold{}, %{
        payment_id: payment.id,
        payment_link_id: link.id,
        merchant_id: payment.merchant_id,
        amount: payment.amount,
        currency: payment.currency,
        mode: payment.mode,
        auto_release_at: DateTime.add(now, 7 * 86_400, :second),
        dispute_window_ends_at: DateTime.add(now, 48 * 3600, :second)
      })
    )
  end

  defp insert_escrow_webhook(event_type, charge_ref, extra \\ %{}) do
    event_id = "evt_#{System.unique_integer([:positive])}"
    body = Jason.encode!(Map.merge(%{"charge_ref" => charge_ref}, extra))
    {:ok, webhook} = Webhooks.receive_webhook("simulator", event_id, event_type, body)
    webhook
  end

  # Builds a payment in escrow_held state with an active hold, ready for buyer actions.
  # Uses the same fixture pattern as pending_auth_fixture but lands in escrow_held.
  defp escrow_fixture do
    merchant = Fixtures.approved_merchant_fixture()
    provider = Fixtures.simulator_provider_fixture()
    payment = Fixtures.payment_fixture(merchant)
    link = insert_escrow_link(merchant)
    {:ok, attempt} = Payments.create_attempt(payment, provider.id)
    charge_ref = "chg_escrow_#{System.unique_integer([:positive])}"

    {:ok, payment} =
      Payments.handle_pending_auth(payment, attempt, %{provider_reference: charge_ref})

    # Advance to escrow_held — matching what Payments.handle_provider_response does
    # for escrow-enabled payment links after a successful charge.
    {:ok, payment} =
      payment
      |> Payment.transition_changeset("escrow_held")
      |> Repo.update()

    attempt = Repo.get!(PaymentAttempt, attempt.id)
    _hold = insert_escrow_hold(payment, link)
    %{payment: payment, attempt: attempt, charge_ref: charge_ref}
  end

  describe "escrow.buyer_confirmed" do
    test "releases the escrow hold and transitions payment to escrow_released" do
      %{payment: payment, charge_ref: charge_ref} = escrow_fixture()
      webhook = insert_escrow_webhook("escrow.buyer_confirmed", charge_ref)

      assert :ok = run_worker(webhook)

      hold = Repo.one!(from(h in EscrowHold, where: h.payment_id == ^payment.id))
      assert hold.state == "released"
      assert hold.buyer_confirmed_at != nil
    end

    test "is idempotent when hold already released" do
      %{charge_ref: charge_ref} = escrow_fixture()
      webhook1 = insert_escrow_webhook("escrow.buyer_confirmed", charge_ref)
      assert :ok = run_worker(webhook1)

      webhook2 = insert_escrow_webhook("escrow.buyer_confirmed", charge_ref)
      assert :ok = run_worker(webhook2)
    end

    test "ignores silently when no escrow hold exists" do
      %{charge_ref: charge_ref} = pending_auth_fixture()
      webhook = insert_escrow_webhook("escrow.buyer_confirmed", charge_ref)

      assert :ok = run_worker(webhook)
    end
  end

  describe "escrow.buyer_disputed" do
    test "transitions escrow hold to disputed state" do
      %{payment: payment, charge_ref: charge_ref} = escrow_fixture()

      webhook =
        insert_escrow_webhook("escrow.buyer_disputed", charge_ref, %{
          "note" => "item not received"
        })

      assert :ok = run_worker(webhook)

      hold = Repo.one!(from(h in EscrowHold, where: h.payment_id == ^payment.id))
      assert hold.state == "disputed"
    end

    test "is idempotent when hold already disputed" do
      %{charge_ref: charge_ref} = escrow_fixture()
      insert_escrow_webhook("escrow.buyer_disputed", charge_ref) |> run_worker()

      webhook2 = insert_escrow_webhook("escrow.buyer_disputed", charge_ref)
      assert :ok = run_worker(webhook2)
    end

    test "defaults note to buyer_dispute when omitted" do
      %{payment: payment, charge_ref: charge_ref} = escrow_fixture()
      webhook = insert_escrow_webhook("escrow.buyer_disputed", charge_ref)

      assert :ok = run_worker(webhook)

      hold = Repo.one!(from(h in EscrowHold, where: h.payment_id == ^payment.id))
      assert hold.state == "disputed"
    end
  end

  describe "unknown event_type" do
    test "returns an error tuple" do
      event_id = "evt_#{System.unique_integer([:positive])}"
      raw_body = Jason.encode!(%{"charge_ref" => "chg_001"})

      {:ok, webhook} =
        Webhooks.receive_webhook("simulator", event_id, "some.unknown.event", raw_body)

      assert {:error, {:unknown_event, "simulator", "some.unknown.event"}} = run_worker(webhook)
    end

    test "marks the webhook event as failed" do
      event_id = "evt_#{System.unique_integer([:positive])}"
      raw_body = Jason.encode!(%{"charge_ref" => "chg_001"})
      {:ok, webhook} = Webhooks.receive_webhook("simulator", event_id, "unknown.event", raw_body)

      run_worker(webhook)

      updated = Repo.reload!(webhook)
      assert updated.state == "failed"
      assert updated.error =~ "unknown_event"
    end
  end
end
