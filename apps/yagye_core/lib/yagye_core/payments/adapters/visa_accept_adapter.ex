defmodule YagyeCore.Payments.Adapters.VisaAcceptAdapter do
  @moduledoc """
  Visa Accept adapter for card-not-present payments via Visa's hosted checkout.

  Uses the Visa Accept PayByLink API — Yagye creates a payment link, redirects
  the customer to Visa's hosted checkout page, and receives status via polling
  or webhook. Card details never touch Yagye's server, minimizing PCI scope.

  ## Authentication
  Uses X-Pay Token (xv2) — same scheme as VisaDirectAdapter.

  ## charge/3 flow
  1. POST /va/v1/apps/{appId}/sellers/{sellerId}/transaction-links
  2. Returns {:pending, %{provider_reference: txnId, redirect_url: linkUrl}}
  3. CheckoutLive redirects customer to linkUrl
  4. Customer completes payment on Visa's hosted page
  5. query_charge/2 polls GET transactions/{transactionId} for final status

  ## query_charge/2 status mapping
  - "Approve"  → {:ok, %{provider_reference: txnId, auth_code: receiptId}}
  - "Pending"  → {:error, error_class: :retryable_error, "pending"}  (keep polling)
  - "Decline"  → {:error, error_class: :definite_failure, "decline"}
  - "Abort"    → {:error, error_class: :definite_failure, "abort"}
  - "Expired"  → {:error, error_class: :definite_failure, "expired"}
  - "Canceled" → {:error, error_class: :definite_failure, "canceled"}

  ## Seller enrollment
  Each merchant must be enrolled via the Enroll Seller endpoint before card
  payments can be processed. The resulting seller_id is stored in the merchant's
  provider_credential alongside Yagye's app_id.

  ## Credentials (stored in provider_credentials.encrypted_payload)
  - "base_url"      — "https://sandbox.api.visa.com" or "https://api.visa.com"
  - "api_key"       — X-Pay Token API key
  - "shared_secret" — X-Pay Token shared secret
  - "app_id"        — Visa Accept application identifier (UUID, 36 chars)
  - "seller_id"     — Merchant's Visa seller identifier (15-char alphanumeric)
  """

  @behaviour YagyeCore.Payments.Providers.ProviderAdapter

  alias YagyeCore.Payments.Adapters.PspHttp
  alias YagyeCore.Payments.Schemas.{Payment, PaymentAttempt}

  @currency_codes %{
    "GHS" => "936",
    "USD" => "840",
    "EUR" => "978",
    "GBP" => "826",
    "NGN" => "566"
  }

  # ── charge/3 ─────────────────────────────────────────────────────────────────

  @impl true
  def charge(%Payment{method: "card"} = payment, %PaymentAttempt{} = attempt, credential) do
    app_id = credential["app_id"]
    seller_id = credential["seller_id"]
    resource_path = "/va/v1/apps/#{app_id}/sellers/#{seller_id}/transaction-links"

    body = %{
      "amount" => %{
        "value" => payment.amount,
        "currency" => iso4217_numeric(payment.currency)
      },
      "device" => %{"deviceId" => "web"},
      "transactionType" => "Payment",
      "transactionDetails" => %{
        "referenceId" => attempt.idempotency_token,
        "description" => get_in(payment.metadata, ["description"]) || "Payment"
      }
    }

    body_json = Jason.encode!(body)

    token =
      x_pay_token(
        credential["api_key"],
        credential["shared_secret"],
        resource_path,
        "",
        body_json
      )

    PspHttp.post(
      "#{credential["base_url"]}#{resource_path}",
      [
        body: body_json,
        headers: [
          {"Content-Type", "application/json"},
          {"Accept", "application/json"},
          {"X-PAY-TOKEN", token},
          {"keyId", credential["api_key"]}
        ],
        receive_timeout: 15_000
      ] ++ extra_req_opts()
    )
    |> translate_charge_response()
  end

  def charge(%Payment{}, %PaymentAttempt{}, _credential) do
    {:error,
     %{
       error_class: :definite_failure,
       response_code: "method_not_supported",
       response_message: "Visa Accept adapter only supports card payments"
     }}
  end

  # ── query_charge/2 ───────────────────────────────────────────────────────────

  @impl true
  def query_charge(%PaymentAttempt{provider_reference: txn_id} = _attempt, credential) do
    app_id = credential["app_id"]
    seller_id = credential["seller_id"]
    resource_path = "/va/v1/apps/#{app_id}/sellers/#{seller_id}/transactions/#{txn_id}"
    token = x_pay_token(credential["api_key"], credential["shared_secret"], resource_path, "", "")

    PspHttp.get(
      "#{credential["base_url"]}#{resource_path}",
      [
        headers: [
          {"Accept", "application/json"},
          {"X-PAY-TOKEN", token},
          {"keyId", credential["api_key"]}
        ],
        receive_timeout: 10_000
      ] ++ extra_req_opts()
    )
    |> translate_query_response()
  end

  # ── Response translators ──────────────────────────────────────────────────────

  defp translate_charge_response(
         {:ok,
          %Req.Response{status: 201, body: %{"transactionId" => txn_id, "linkUrl" => link_url}}}
       ) do
    {:pending, %{provider_reference: txn_id, redirect_url: link_url}}
  end

  defp translate_charge_response({:ok, %Req.Response{status: 400, body: body}}) do
    {:error,
     %{
       error_class: :definite_failure,
       response_code: "invalid_request",
       response_message: extract_error_message(body)
     }}
  end

  defp translate_charge_response({:ok, %Req.Response{status: 401}}) do
    {:error,
     %{error_class: :definite_failure, response_code: "auth_failed", response_message: nil}}
  end

  defp translate_charge_response({:ok, %Req.Response{status: status}}) do
    {:error,
     %{error_class: :retryable_error, response_code: "http_#{status}", response_message: nil}}
  end

  defp translate_charge_response({:error, %{reason: :timeout}}) do
    {:error, %{error_class: :indeterminate, response_code: "timeout", response_message: nil}}
  end

  defp translate_charge_response({:error, _}) do
    {:error,
     %{error_class: :indeterminate, response_code: "network_error", response_message: nil}}
  end

  defp translate_query_response(
         {:ok, %Req.Response{status: 200, body: %{"status" => "Approve"} = body}}
       ) do
    {:ok,
     %{
       provider_reference: to_string(body["transactionId"] || body["vabsTransId"] || ""),
       auth_code: body["receiptId"]
     }}
  end

  defp translate_query_response({:ok, %Req.Response{status: 200, body: %{"status" => "Pending"}}}) do
    {:error, %{error_class: :retryable_error, response_code: "pending", response_message: nil}}
  end

  defp translate_query_response({:ok, %Req.Response{status: 200, body: %{"status" => status}}})
       when status in ["Decline", "Abort", "Expired", "Canceled"] do
    {:error,
     %{
       error_class: :definite_failure,
       response_code: String.downcase(status),
       response_message: nil
     }}
  end

  defp translate_query_response({:ok, %Req.Response{status: 404}}) do
    {:error, %{error_class: :indeterminate, response_code: "not_found", response_message: nil}}
  end

  defp translate_query_response({:ok, %Req.Response{status: status}}) do
    {:error,
     %{error_class: :retryable_error, response_code: "http_#{status}", response_message: nil}}
  end

  defp translate_query_response({:error, %{reason: :timeout}}) do
    {:error, %{error_class: :indeterminate, response_code: "timeout", response_message: nil}}
  end

  defp translate_query_response({:error, _}) do
    {:error,
     %{error_class: :indeterminate, response_code: "network_error", response_message: nil}}
  end

  # ── Helpers ───────────────────────────────────────────────────────────────────

  defp x_pay_token(api_key, shared_secret, resource_path, query_string, body) do
    timestamp = DateTime.utc_now() |> DateTime.to_unix()
    payload = "#{api_key}#{timestamp}#{resource_path}#{query_string}#{body}"
    hash = :crypto.mac(:hmac, :sha256, shared_secret, payload) |> Base.encode16(case: :lower)
    "xv2:#{timestamp}:#{hash}"
  end

  defp iso4217_numeric(currency) do
    Map.get(@currency_codes, String.upcase(currency), currency)
  end

  defp extract_error_message(%{"message" => msg}) when is_binary(msg), do: msg
  defp extract_error_message(%{"errorMessages" => [%{"message" => msg} | _]}), do: msg
  defp extract_error_message(_), do: "visa_error"

  defp extra_req_opts, do: Application.get_env(:yagye_core, :visa_accept_req_opts, [])
end
