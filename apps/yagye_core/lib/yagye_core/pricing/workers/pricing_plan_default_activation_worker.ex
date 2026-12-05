defmodule YagyeCore.Pricing.Workers.PricingPlanDefaultActivationWorker do
  @moduledoc false

  use Oban.Worker, queue: :default, max_attempts: 3

  alias YagyeCore.Pricing

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    Pricing.apply_scheduled_defaults()
  end
end
