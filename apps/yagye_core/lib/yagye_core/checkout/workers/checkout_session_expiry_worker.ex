defmodule YagyeCore.Checkout.Workers.CheckoutSessionExpiryWorker do
  @moduledoc """
  Periodic worker that transitions timed-out checkout sessions to `expired`.

  A session's `expires_at` is set at creation time (typically 2 hours for
  invoice links). The LiveView checkout redirects customers to the cancel URL
  when the session expires client-side, but the server-side state is only
  updated here — not at the moment the timer fires.

  Runs every 15 minutes. Processes up to 500 sessions per run to bound
  transaction time; subsequent runs catch any remainder.
  """

  use Oban.Worker, queue: :events, max_attempts: 2

  require Logger

  import Ecto.Query

  alias YagyeCore.Checkout.Schemas.CheckoutSession
  alias YagyeCore.CheckoutSessions
  alias YagyeCore.Repo

  @batch_limit 500

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    now = DateTime.utc_now()

    timed_out =
      from(cs in CheckoutSession,
        where: cs.state in ["open", "processing"] and cs.expires_at < ^now,
        order_by: [asc: cs.expires_at],
        limit: @batch_limit
      )
      |> Repo.all()

    expire_all(timed_out)
  end

  defp expire_all([]), do: :ok

  defp expire_all(sessions) do
    {ok, failed} =
      Enum.split_with(sessions, &match?({:ok, _}, CheckoutSessions.expire_session(&1)))

    Logger.info(
      "[session_expiry] expired timed-out sessions",
      expired: length(ok),
      failed: length(failed)
    )

    :ok
  end
end
