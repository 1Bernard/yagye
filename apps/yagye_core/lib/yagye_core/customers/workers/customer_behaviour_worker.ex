defmodule YagyeCore.Customers.Workers.CustomerBehaviourWorker do
  @moduledoc """
  Recomputes behavioural features for a single customer.

  Triggered two ways:
    1. Event-driven: enqueued by the checkout controller after a payment.succeeded
       event so the merchant sees fresh signals within seconds of a transaction.
    2. Nightly cron: `CustomerBehaviourRefreshWorker` fans out one job per active
       customer to keep features current even for quiet periods.
  """

  use Oban.Worker, queue: :projections, max_attempts: 3, unique: [period: 300]

  require Logger

  alias YagyeCore.CustomerFeatures

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"customer_id" => customer_id}}) do
    case CustomerFeatures.compute_and_store(customer_id) do
      {:ok, _feature} ->
        Logger.debug("[customer_behaviour] computed features", customer_id: customer_id)
        :ok

      {:error, reason} ->
        Logger.warning("[customer_behaviour] computation failed",
          customer_id: customer_id,
          reason: inspect(reason)
        )

        {:error, reason}
    end
  end
end
