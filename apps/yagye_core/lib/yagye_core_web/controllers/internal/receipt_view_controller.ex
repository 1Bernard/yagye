defmodule YagyeCoreWeb.Controllers.Internal.ReceiptViewController do
  @moduledoc false

  use YagyeCoreWeb, :controller

  action_fallback YagyeCoreWeb.FallbackController

  import Ecto.Query

  alias YagyeCore.Checkout.Schemas.MerchantCheckoutConfig
  alias YagyeCore.Escrow.Schemas.EscrowHold
  alias YagyeCore.Payments
  alias YagyeCore.Repo

  @escrow_states ~w[escrow_held escrow_disputed]

  # GET /internal/payments/:public_id/receipt
  # No merchant auth — public_id is the capability. Non-succeeded/escrow payments return 404.
  def show(conn, %{"public_id" => public_id}) do
    with {:ok, payment} <- Payments.get_payment(public_id),
         :ok <- ensure_viewable(payment) do
      payment = Repo.preload(payment, [:customer, :merchant])
      config = Repo.get(MerchantCheckoutConfig, payment.merchant_id)
      hold = if payment.state in @escrow_states, do: fetch_hold(payment.id), else: nil

      conn
      |> put_status(:ok)
      |> json(render_receipt(payment, config, hold))
    else
      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})

      {:error, :not_viewable} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})
    end
  end

  defp ensure_viewable(%{state: state})
       when state in ~w[succeeded refunded partially_refunded escrow_held escrow_disputed],
       do: :ok

  defp ensure_viewable(_), do: {:error, :not_viewable}

  defp fetch_hold(payment_id) do
    Repo.one(from h in EscrowHold, where: h.payment_id == ^payment_id, limit: 1)
  end

  defp render_receipt(payment, config, hold) do
    merchant = payment.merchant
    customer = payment.customer

    %{
      payment: %{
        public_id: payment.public_id,
        state: payment.state,
        amount: payment.amount,
        currency: payment.currency,
        description: payment.description,
        method: payment.method,
        mode: payment.mode,
        metadata: payment.metadata,
        refunded_amount: payment.refunded_amount,
        inserted_at: payment.inserted_at
      },
      escrow_hold:
        hold &&
          %{
            public_id: hold.public_id,
            state: hold.state,
            auto_release_at: hold.auto_release_at && DateTime.to_iso8601(hold.auto_release_at)
          },
      merchant: %{
        trading_name: merchant.trading_name,
        default_currency: merchant.default_currency,
        country: merchant.country,
        receipt_settings: merchant.receipt_settings || %{}
      },
      customer: customer && %{name: customer.name},
      checkout_config:
        config &&
          %{
            logo_url: config.logo_url,
            display_name: config.display_name
          }
    }
  end
end
