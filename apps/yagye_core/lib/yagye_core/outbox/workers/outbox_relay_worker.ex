defmodule YagyeCore.Outbox.Workers.OutboxRelayWorker do
  @moduledoc false

  # Reads undelivered outbox_messages in id order (guaranteed insertion order)
  # and dispatches them to the appropriate downstream worker.
  #
  # At P7: destination "internal:projections" → dispatches projection workers.
  # At P14: "kafka:*" destinations will be added here to publish to Kafka topics.
  #
  # Scheduled via Oban cron (see Application). Self-reschedules immediately
  # when a full batch is found so bursts drain without waiting for the next tick.

  use Oban.Worker, queue: :events, max_attempts: 1

  require Logger

  import Ecto.Query

  alias YagyeCore.Invoices.Workers.InvoiceReconciliationWorker
  alias YagyeCore.MerchantWebhooks.Workers.WebhookDispatchWorker
  alias YagyeCore.Outbox.EventEnvelope
  alias YagyeCore.Outbox.KafkaProducer
  alias YagyeCore.Outbox.Schemas.OutboxMessage
  alias YagyeCore.Projections.Workers.{MerchantBalanceProjection, PaymentSummaryProjection}

  alias YagyeCore.Reconciliation.Workers.{
    ReconciliationSettlementWorker,
    ReconciliationTriggerWorker
  }

  alias YagyeCore.Repo

  @batch_size 50
  @max_publish_attempts 5

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    {:ok, count} =
      Repo.transaction(fn ->
        messages = fetch_batch()
        Enum.each(messages, &dispatch/1)
        length(messages)
      end)

    if count == @batch_size do
      # Full batch — more rows likely waiting, schedule immediately
      __MODULE__.new(%{}) |> Oban.insert()
    end

    :ok
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp fetch_batch do
    from(m in OutboxMessage,
      where: is_nil(m.published_at) and m.publish_attempts < ^@max_publish_attempts,
      order_by: [asc: m.id],
      limit: @batch_size,
      lock: "FOR UPDATE SKIP LOCKED"
    )
    |> Repo.all()
  end

  defp dispatch(%OutboxMessage{destination: "internal:projections"} = msg) do
    envelope = EventEnvelope.from_map(msg.envelope)

    workers = projection_workers_for(envelope.event_type)

    results =
      Enum.map(workers, fn worker ->
        worker.new(%{"outbox_id" => msg.id, "envelope" => msg.envelope})
        |> Oban.insert()
      end)

    if Enum.all?(results, &match?({:ok, _}, &1)) do
      kafka_producer().publish(envelope)
      maybe_dispatch_webhooks(msg, envelope)
      msg |> OutboxMessage.mark_published_changeset() |> Repo.update()
    else
      msg |> OutboxMessage.mark_failed_changeset(:dispatch_error) |> Repo.update()
    end
  end

  defp dispatch(%OutboxMessage{destination: "kafka:" <> _} = msg) do
    envelope = EventEnvelope.from_map(msg.envelope)

    case kafka_producer().publish(envelope) do
      :ok ->
        msg |> OutboxMessage.mark_published_changeset() |> Repo.update()

      {:error, reason} ->
        Logger.warning("Kafka-only outbox publish failed",
          event_type: envelope.event_type,
          reason: inspect(reason)
        )

        msg |> OutboxMessage.mark_failed_changeset(:kafka_error) |> Repo.update()
    end
  end

  defp dispatch(%OutboxMessage{} = msg) do
    msg |> OutboxMessage.mark_failed_changeset(:unknown_destination) |> Repo.update()
  end

  defp kafka_producer do
    Application.get_env(:yagye_core, :kafka_producer, KafkaProducer)
  end

  # Maps event_type → list of projection workers that care about it
  defp projection_workers_for(event_type) do
    []
    |> maybe_add(
      String.starts_with?(event_type, "payment.") or event_type == "dispute.resolved",
      PaymentSummaryProjection
    )
    |> maybe_add(
      event_type in ~w[payment.succeeded payment.failed payment.refunded payment.partially_refunded payment.escrow_released],
      MerchantBalanceProjection
    )
    |> maybe_add(event_type == "settlement.batch.settled", ReconciliationTriggerWorker)
    |> maybe_add(event_type == "reconciliation.run.completed", ReconciliationSettlementWorker)
    |> maybe_add(event_type == "checkout_session.completed", InvoiceReconciliationWorker)
  end

  defp maybe_add(list, true, worker), do: [worker | list]
  defp maybe_add(list, false, _worker), do: list

  # Internal Core event types eligible for merchant webhook fan-out.
  # WebhookDispatchWorker translates these to merchant-facing names before delivery.
  @webhook_eligible ~w[
    payment.succeeded payment.failed payment.refunded payment.partially_refunded payment.disputed
    dispute.opened dispute.evidence_submitted dispute.resolved
    payout.created payout.paid payout.failed payout.returned
    merchant.kyb.approved merchant.kyb.rejected
  ]

  defp maybe_dispatch_webhooks(msg, %EventEnvelope{event_type: event_type} = envelope)
       when event_type in @webhook_eligible do
    WebhookDispatchWorker.new(%{
      "outbox_id" => msg.id,
      "envelope" => envelope |> EventEnvelope.to_map()
    })
    |> Oban.insert()
  end

  defp maybe_dispatch_webhooks(_msg, _envelope), do: :ok
end
