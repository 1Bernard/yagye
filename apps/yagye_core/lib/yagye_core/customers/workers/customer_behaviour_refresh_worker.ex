defmodule YagyeCore.Customers.Workers.CustomerBehaviourRefreshWorker do
  @moduledoc """
  Nightly cron worker that fans out CustomerBehaviourWorker jobs for every
  customer who has had a succeeded payment in the last 90 days, across all
  merchants. Runs at 03:30 UTC (03:30 WAT — after the dispute escalation job).
  """

  use Oban.Worker, queue: :projections, max_attempts: 2

  require Logger

  import Ecto.Query

  alias YagyeCore.Customers.Workers.CustomerBehaviourWorker
  alias YagyeCore.Merchants.Schemas.Merchant
  alias YagyeCore.Repo

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    cutoff = DateTime.add(DateTime.utc_now(), -90, :day)

    customer_ids =
      from(c in "customers",
        join: p in "payments",
        on: p.customer_id == c.id,
        where: p.state == "succeeded" and p.inserted_at >= ^cutoff,
        distinct: true,
        select: c.id
      )
      |> Repo.all()

    jobs =
      Enum.map(customer_ids, fn id ->
        CustomerBehaviourWorker.new(%{"customer_id" => id})
      end)

    {count, _} = Oban.insert_all(jobs)

    Logger.info("[customer_behaviour_refresh] enqueued jobs",
      customer_count: length(customer_ids),
      jobs_inserted: count
    )

    :ok
  end
end
