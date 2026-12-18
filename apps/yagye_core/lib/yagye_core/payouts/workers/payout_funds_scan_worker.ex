defmodule YagyeCore.Payouts.Workers.PayoutFundsScanWorker do
  @moduledoc """
  Triggered after each settlement sweep. Re-queues all `awaiting_funds` payouts
  for a given merchant+currency+mode so the saga can retry now that the sweep
  has held back funds in merchant_payable.
  """

  use Oban.Worker,
    queue: :payouts,
    max_attempts: 3,
    unique: [period: 300, fields: [:args], keys: [:merchant_id, :currency, :mode]]

  import Ecto.Query

  alias YagyeCore.Payouts.Schemas.Payout
  alias YagyeCore.Payouts.Workers.PayoutSagaWorker
  alias YagyeCore.Repo

  @impl Oban.Worker
  def perform(%Oban.Job{
        args: %{"merchant_id" => merchant_id, "currency" => currency, "mode" => mode}
      }) do
    payouts =
      Repo.all(
        from(p in Payout,
          where:
            p.merchant_id == ^merchant_id and
              p.currency == ^currency and
              p.mode == ^mode and
              p.state == "awaiting_funds" and
              p.is_disbursement == true,
          order_by: [asc: p.inserted_at]
        )
      )

    Enum.each(payouts, fn payout ->
      PayoutSagaWorker.new(%{payout_id: payout.id})
      |> Oban.insert()
    end)

    :ok
  end
end
