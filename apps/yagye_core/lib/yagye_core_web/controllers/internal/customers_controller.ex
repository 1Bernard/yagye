defmodule YagyeCoreWeb.Controllers.Internal.CustomersController do
  @moduledoc false

  use YagyeCoreWeb, :controller

  alias YagyeCore.CustomerFeatures
  alias YagyeCore.Customers
  alias YagyeCore.Merchants
  alias YagyeCoreWeb.Controllers.Customers.CustomerJSON
  alias YagyeCoreWeb.Response

  action_fallback YagyeCoreWeb.FallbackController

  # GET /internal/merchants/:merchant_code/customers
  def index(conn, %{"merchant_code" => merchant_code} = params) do
    opts =
      [limit: params["limit"], starting_after: params["starting_after"]]
      |> Keyword.reject(fn {_, v} -> is_nil(v) end)

    with {:ok, merchant} <- Merchants.get_merchant(merchant_code),
         {:ok, page} <- Customers.list_customers(merchant.id, opts) do
      Response.ok(conn, CustomerJSON.list(page))
    end
  end

  # GET /internal/customers/:id
  def show(conn, %{"id" => id}) do
    with {:ok, customer} <- Customers.get_customer(id) do
      Response.ok(conn, CustomerJSON.data(customer))
    end
  end

  # GET /internal/customers/:id/behaviour
  def behaviour(conn, %{"id" => id}) do
    with {:ok, customer} <- Customers.get_customer(id) do
      feature = CustomerFeatures.get_features(customer.id)
      Response.ok(conn, behaviour_json(customer, feature))
    end
  end

  defp behaviour_json(customer, nil) do
    %{
      object: "customer_behaviour",
      customer_id: customer.public_id,
      computed: false
    }
  end

  defp behaviour_json(customer, f) do
    %{
      object: "customer_behaviour",
      customer_id: customer.public_id,
      computed: true,
      computed_at: f.computed_at,
      payment_count_30d: f.payment_count_30d,
      payment_count_90d: f.payment_count_90d,
      payment_count_total: f.payment_count_total,
      first_payment_at: f.first_payment_at,
      last_payment_at: f.last_payment_at,
      days_since_last_payment: f.days_since_last_payment,
      preferred_method: f.preferred_method,
      invoice_count: f.invoice_count,
      invoice_paid_count: f.invoice_paid_count,
      invoice_response_rate: to_float(f.invoice_response_rate),
      avg_invoice_payment_days: to_float(f.avg_invoice_payment_days),
      avg_sessions_per_payment: to_float(f.avg_sessions_per_payment),
      is_lapsed: f.is_lapsed,
      clv_trend: f.clv_trend,
      churn_score: to_float(f.churn_score),
      churn_risk: f.churn_risk
    }
  end

  defp to_float(nil), do: nil
  defp to_float(%Decimal{} = d), do: Decimal.to_float(d)
  defp to_float(v), do: v
end
