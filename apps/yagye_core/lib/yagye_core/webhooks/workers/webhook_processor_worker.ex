defmodule YagyeCore.Webhooks.Workers.WebhookProcessorWorker do
  @moduledoc false

  use Oban.Worker, queue: :webhooks, max_attempts: 5

  alias YagyeCore.Disputes
  alias YagyeCore.Escrow
  alias YagyeCore.Payments
  alias YagyeCore.Payouts
  alias YagyeCore.Payouts.Schemas.Payout
  alias YagyeCore.Repo
  alias YagyeCore.Risk.Workers.ProviderHealthWorker
  alias YagyeCore.Routing.CircuitBreaker
  alias YagyeCore.Webhooks
  alias YagyeCore.Webhooks.Schemas.WebhookEvent

  @settled_payment_states ~w(succeeded cancelled refunded partially_refunded escrow_held escrow_released)

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"webhook_event_id" => id}}) do
    webhook = Repo.get!(WebhookEvent, id)

    # Idempotency guard: a prior attempt already completed successfully.
    if webhook.state == "processed" do
      :ok
    else
      payload = Jason.decode!(webhook.raw_body)

      case route(webhook.provider_code, webhook.event_type, payload) do
        :ok ->
          Webhooks.mark_processed(webhook)
          :ok

        {:error, reason} ->
          Webhooks.mark_failed(webhook, inspect(reason))
          {:error, reason}
      end
    end
  end

  # ── Simulator ────────────────────────────────────────────────────────────────

  defp route("simulator", "charge.succeeded", %{"charge_ref" => charge_ref} = payload) do
    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(charge_ref),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id) do
      result = {:ok, %{provider_reference: charge_ref, auth_code: payload["auth_code"]}}
      process_payment_webhook(attempt, payment, result)
    end
  end

  defp route("simulator", "charge.failed", %{"charge_ref" => charge_ref} = payload) do
    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(charge_ref),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id) do
      result =
        {:error,
         %{
           error_class: :definite_failure,
           response_code: payload["decline_code"] || "webhook_declined",
           response_message: nil
         }}

      process_payment_webhook(attempt, payment, result)
    end
  end

  defp route("simulator", "charge.disputed", %{"charge_ref" => charge_ref} = payload) do
    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(charge_ref),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id) do
      attrs = %{
        reason: payload["reason"] || "chargeback",
        network: payload["network"] || "unknown",
        amount: payload["amount_minor"] || payment.amount
      }

      case Disputes.create_dispute(payment, attrs) do
        {:ok, _} -> :ok
        {:error, {:not_disputable, _}} -> :ok
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp route("simulator", "charge.dispute.retracted", %{"charge_ref" => charge_ref}) do
    retract_dispute_by_provider_ref(charge_ref)
  end

  defp route("simulator", "escrow.buyer_confirmed", %{"charge_ref" => charge_ref}) do
    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(charge_ref),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id),
         {:ok, hold} <- Escrow.find_held_for_payment(payment.id) do
      case Escrow.confirm_release(hold.public_id, attempt) do
        {:ok, _} -> :ok
        # Already released — idempotent
        {:error, :invalid_state} -> :ok
        {:error, reason} -> {:error, reason}
      end
    else
      # Payment has no escrow hold — not an escrow payment; ignore silently
      {:error, :not_found} -> :ok
    end
  end

  defp route("simulator", "escrow.buyer_disputed", %{"charge_ref" => charge_ref} = payload) do
    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(charge_ref),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id),
         {:ok, hold} <- Escrow.find_held_for_payment(payment.id) do
      note = Map.get(payload, "note", "buyer_dispute")

      case Escrow.open_dispute(hold.public_id, "buyer", note) do
        {:ok, _} -> :ok
        # Already disputed or released — idempotent
        {:error, :invalid_state} -> :ok
        {:error, reason} -> {:error, reason}
      end
    else
      {:error, :not_found} -> :ok
    end
  end

  # ── Flutterwave ──────────────────────────────────────────────────────────────
  # Flutterwave uses the numeric transaction id (data.id) as the canonical
  # identifier. The provider_reference stored on the attempt is to_string(data.id).

  defp route("flutterwave", "charge.completed", %{"data" => data}) do
    id_str = to_string(data["id"])

    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(id_str),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id) do
      result = flutterwave_result(data, id_str)
      process_payment_webhook(attempt, payment, result)
    end
  end

  defp route("flutterwave", "charge.dispute.retracted", %{"data" => data}) do
    retract_dispute_by_provider_ref(to_string(data["id"]))
  end

  # ── Paystack ─────────────────────────────────────────────────────────────────
  # Paystack uses the transaction reference string (which Yagye sets to the
  # idempotency_token) as the canonical identifier.

  defp route("paystack", "charge.success", %{"data" => data}) do
    ref = data["reference"]

    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(ref),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id) do
      result = {:ok, %{provider_reference: ref, auth_code: nil}}
      process_payment_webhook(attempt, payment, result)
    end
  end

  defp route("paystack", "charge.failed", %{"data" => data}) do
    ref = data["reference"]

    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(ref),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id) do
      result =
        {:error,
         %{
           error_class: :definite_failure,
           response_code: "ps_failed",
           response_message: data["gateway_response"]
         }}

      process_payment_webhook(attempt, payment, result)
    end
  end

  # Paystack Transfer webhooks — handle merchant payout completions.
  # The transfer_code stored as provider_reference on the Payout is the lookup key.

  defp route("paystack", "transfer.success", %{"data" => data}) do
    ref = data["transfer_code"]

    case Repo.get_by(Payout, provider_reference: ref) do
      nil ->
        :ok

      payout ->
        Payouts.mark_paid(payout, ref)
        :ok
    end
  end

  defp route("paystack", "transfer.failed", %{"data" => data}) do
    ref = data["transfer_code"]

    case Repo.get_by(Payout, provider_reference: ref) do
      nil ->
        :ok

      payout ->
        Payouts.mark_returned(payout, "transfer_failed")
        :ok
    end
  end

  defp route("paystack", "transfer.reversed", %{"data" => data}) do
    ref = data["transfer_code"]

    case Repo.get_by(Payout, provider_reference: ref) do
      nil ->
        :ok

      payout ->
        Payouts.mark_returned(payout, "transfer_reversed")
        :ok
    end
  end

  defp route("paystack", "charge.dispute.retracted", %{"data" => data}) do
    retract_dispute_by_provider_ref(data["reference"])
  end

  # ── Stripe ───────────────────────────────────────────────────────────────────
  # Stripe uses PaymentIntent ids (pi_...) as the canonical lookup key.
  # These are stored as provider_reference on the PaymentAttempt.

  defp route("stripe", "payment_intent.succeeded", %{"data" => %{"object" => intent}}) do
    pi_id = intent["id"]

    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(pi_id),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id) do
      charge_id = get_in(intent, ["latest_charge"])
      result = {:ok, %{provider_reference: pi_id, auth_code: charge_id}}
      process_payment_webhook(attempt, payment, result)
    end
  end

  defp route("stripe", "payment_intent.payment_failed", %{"data" => %{"object" => intent}}) do
    pi_id = intent["id"]
    err_msg = get_in(intent, ["last_payment_error", "message"])

    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(pi_id),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id) do
      result =
        {:error,
         %{
           error_class: :definite_failure,
           response_code: "stripe_failed",
           response_message: err_msg
         }}

      process_payment_webhook(attempt, payment, result)
    end
  end

  defp route("stripe", "payment_intent.canceled", %{"data" => %{"object" => intent}}) do
    pi_id = intent["id"]

    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(pi_id),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id) do
      result =
        {:error,
         %{
           error_class: :definite_failure,
           response_code: "canceled",
           response_message: intent["cancellation_reason"]
         }}

      process_payment_webhook(attempt, payment, result)
    end
  end

  defp route("stripe", "charge.dispute.updated", %{"data" => %{"object" => dispute}}) do
    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(dispute["payment_intent"]),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id) do
      maybe_retract_dispute(payment.id, dispute["status"])
    end

    :ok
  end

  # Ignore other Stripe events (checkout sessions, customers, etc.)
  defp route("stripe", _event_type, _payload), do: :ok

  # ── Fallthrough ───────────────────────────────────────────────────────────────

  defp route(provider, event_type, _payload),
    do: {:error, {:unknown_event, provider, event_type}}

  # ── Helpers ───────────────────────────────────────────────────────────────────

  defp maybe_retract_dispute(payment_id, status) when status in ["won", "charge_refunded"] do
    with {:ok, d} <- Disputes.find_open_dispute_for_payment(payment_id) do
      Disputes.retract_dispute(d)
    end
  end

  defp maybe_retract_dispute(_payment_id, _status), do: :ok

  defp process_payment_webhook(attempt, payment, result) do
    cond do
      payment.state in @settled_payment_states ->
        :ok

      payment.state == "failed" and not match?({:ok, _}, result) ->
        :ok

      true ->
        attempt = Repo.preload(attempt, :provider)
        update_circuit_breaker(attempt, result)
        Payments.handle_provider_response(payment, attempt, result)
        :ok
    end
  end

  defp update_circuit_breaker(attempt, {:ok, _}) do
    CircuitBreaker.record_success(attempt.provider_id)

    if attempt.provider,
      do: ProviderHealthWorker.update_one(attempt.provider_id, attempt.provider.code)
  end

  defp update_circuit_breaker(attempt, {:error, %{error_class: class}})
       when class in [:definite_failure, :retryable_error] do
    CircuitBreaker.record_failure(attempt.provider_id)

    if attempt.provider,
      do: ProviderHealthWorker.update_one(attempt.provider_id, attempt.provider.code)
  end

  defp update_circuit_breaker(_attempt, _result), do: :ok

  defp retract_dispute_by_provider_ref(ref) do
    with {:ok, attempt} <- Payments.get_attempt_by_provider_ref(ref),
         {:ok, payment} <- Payments.get_payment_by_id(attempt.payment_id),
         {:ok, dispute} <- Disputes.find_open_dispute_for_payment(payment.id) do
      case Disputes.retract_dispute(dispute) do
        {:ok, _} -> :ok
        {:error, reason} -> {:error, reason}
      end
    else
      {:error, :not_found} -> :ok
    end
  end

  defp flutterwave_result(%{"status" => "successful", "flw_ref" => flw_ref}, id_str) do
    {:ok, %{provider_reference: id_str, auth_code: flw_ref}}
  end

  defp flutterwave_result(%{"status" => status}, _id_str) do
    {:error,
     %{error_class: :definite_failure, response_code: "flw_#{status}", response_message: nil}}
  end
end
