defmodule YagyeCoreWeb.Controllers.Internal.ReceiptViewController do
  @moduledoc false

  use YagyeCoreWeb, :controller

  action_fallback YagyeCoreWeb.FallbackController

  alias YagyeCore.Checkout.Schemas.MerchantCheckoutConfig
  alias YagyeCore.Payments
  alias YagyeCore.Repo

  # GET /internal/payments/:public_id/receipt
  # No merchant auth — public_id is the capability. Non-succeeded payments return 404.
  def show(conn, %{"public_id" => public_id}) do
    with {:ok, payment} <- Payments.get_payment(public_id),
         :ok <- ensure_succeeded(payment) do
      payment = Repo.preload(payment, [:customer, :merchant])
      config = Repo.get(MerchantCheckoutConfig, payment.merchant_id)

      conn
      |> put_status(:ok)
      |> json(render_receipt(payment, config))
    else
      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})

      {:error, :not_succeeded} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})
    end
  end

  defp ensure_succeeded(%{state: state})
       when state in ~w[succeeded refunded partially_refunded],
       do: :ok

  defp ensure_succeeded(_), do: {:error, :not_succeeded}

  defp render_receipt(payment, config) do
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
