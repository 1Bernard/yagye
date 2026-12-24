defmodule YagyeCore.Payments.Adapters.VisaDirectAdapter do
  @moduledoc """
  Visa Direct adapter for push-fund disbursements to Visa debit/prepaid cards.

  Implements the Visa Direct Push Funds Transfer (OCT) API, which lets Yagye
  credit a recipient's Visa card directly — a payout rail complementary to
  MTN MoMo for recipients who hold Visa-branded cards.

  ## Authentication
  Uses X-Pay Token (xv2). Per request:
    payload  = apiKey + utcTimestamp + resourcePath + queryString + requestBody
    hash     = HMAC-SHA256(payload, sharedSecret) |> hex-encode lowercase
    header   = "X-PAY-TOKEN: xv2:{timestamp}:{hash}"
    + keyId  = apiKey (separate header)

  ## Disbursement flow
  POST /visadirect/fundstransfer/v1/pushfundstransactions
  Synchronous: Visa returns a final actionCode in the same response.
  actionCode "00" = approved; anything else = declined.

  ## charge/3 and query_charge/2
  Not supported — this adapter is payout-only. Both return method_not_supported.

  ## Credentials (stored in provider_credentials.encrypted_payload)
  - "base_url"              — "https://sandbox.api.visa.com" or "https://api.visa.com"
  - "api_key"               — X-Pay Token API key
  - "shared_secret"         — X-Pay Token shared secret (set during portal setup)
  - "acquiring_bin"         — Yagye's BIN assigned by Visa (e.g. "408999" in sandbox)
  - "sender_account_number" — Yagye's sender account number (Visa-assigned)
  - "acquirer_country_code" — ISO 3166-1 numeric country code ("288" for Ghana)

  ## Sandbox test values
  - acquiring_bin: "408999"
  - sender_account_number: "4957030420210512"
  - recipient card: "4957030420210454" → approved (actionCode "00")
  """

  @behaviour YagyeCore.Payments.Providers.ProviderAdapter

  alias YagyeCore.Payments.Adapters.PspHttp
  alias YagyeCore.Payments.Schemas.{Payment, PaymentAttempt}

  @push_path "/visadirect/fundstransfer/v1/pushfundstransactions"

  # ── Public callbacks ──────────────────────────────────────────────────────────

  @impl true
  def charge(%Payment{}, %PaymentAttempt{}, _credential) do
    {:error,
     %{
       error_class: :definite_failure,
       response_code: "method_not_supported",
       response_message: "Visa Direct adapter only supports disbursements"
     }}
  end

  @impl true
  def query_charge(%PaymentAttempt{}, _credential) do
    {:error,
     %{
       error_class: :definite_failure,
       response_code: "method_not_supported",
       response_message: "Visa Direct adapter only supports disbursements"
     }}
  end

  @impl true
  def disburse(
        %{
          amount: amount,
          currency: currency,
          reference: ref,
          recipient_card: card_number
        } = params,
        credential
      ) do
    stan = :rand.uniform(999_999) |> Integer.to_string() |> String.pad_leading(6, "0")

    body = %{
      "systemsTraceAuditNumber" => stan,
      "retrievalReferenceNumber" => build_rrn(ref),
      "localTransactionDateTime" => local_datetime(),
      "acquiringBin" => credential["acquiring_bin"],
      "acquirerCountryCode" => credential["acquirer_country_code"] || "288",
      "senderAccountNumber" => credential["sender_account_number"],
      "senderName" => "Yagye Limited",
      "amount" => format_amount(amount),
      "transactionCurrencyCode" => currency,
      "recipientPrimaryAccountNumber" => card_number,
      "recipientName" => Map.get(params, :recipient_name, ""),
      "businessApplicationId" => "FD"
    }

    body_json = Jason.encode!(body)

    token =
      x_pay_token(credential["api_key"], credential["shared_secret"], @push_path, "", body_json)

    PspHttp.post(
      "#{credential["base_url"]}#{@push_path}",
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
    |> translate_disburse_response()
  end

  def disburse(_params, _credential) do
    {:error,
     %{
       error_class: :definite_failure,
       response_code: "missing_params",
       response_message: "recipient_card, amount, currency and reference are required"
     }}
  end

  # ── Response translators ──────────────────────────────────────────────────────

  defp translate_disburse_response(
         {:ok,
          %Req.Response{
            status: 200,
            body: %{"actionCode" => "00", "transactionIdentifier" => txn_id}
          }}
       ) do
    {:ok, %{provider_reference: to_string(txn_id)}}
  end

  defp translate_disburse_response(
         {:ok,
          %Req.Response{status: 200, body: %{"actionCode" => code, "responseMessage" => msg}}}
       ) do
    {:error,
     %{
       error_class: :definite_failure,
       response_code: "visa_#{code}",
       response_message: msg
     }}
  end

  defp translate_disburse_response(
         {:ok, %Req.Response{status: 200, body: %{"actionCode" => code}}}
       ) do
    {:error,
     %{error_class: :definite_failure, response_code: "visa_#{code}", response_message: nil}}
  end

  defp translate_disburse_response({:ok, %Req.Response{status: status, body: body}})
       when status in [400, 422] do
    {:error,
     %{
       error_class: :definite_failure,
       response_code: "invalid_request",
       response_message: extract_error_message(body)
     }}
  end

  defp translate_disburse_response({:ok, %Req.Response{status: 401}}) do
    {:error,
     %{error_class: :definite_failure, response_code: "auth_failed", response_message: nil}}
  end

  defp translate_disburse_response({:ok, %Req.Response{status: status}}) do
    {:error,
     %{error_class: :retryable_error, response_code: "http_#{status}", response_message: nil}}
  end

  defp translate_disburse_response({:error, %{reason: :timeout}}) do
    {:error, %{error_class: :indeterminate, response_code: "timeout", response_message: nil}}
  end

  defp translate_disburse_response({:error, _}) do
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

  defp local_datetime do
    NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second) |> NaiveDateTime.to_iso8601()
  end

  # RRN must be exactly 12 characters — derived from the payout reference.
  defp build_rrn(ref) do
    ref
    |> to_string()
    |> String.replace("-", "")
    |> String.slice(0, 12)
    |> String.pad_trailing(12, "0")
  end

  defp format_amount(amount_minor) do
    major = amount_minor / 100

    if major == trunc(major) do
      "#{trunc(major)}.00"
    else
      :erlang.float_to_binary(major, decimals: 2)
    end
  end

  defp extract_error_message(body) when is_map(body) do
    body["message"] || body["responseMessage"] || "visa_error"
  end

  defp extract_error_message(_), do: "visa_error"

  defp extra_req_opts, do: Application.get_env(:yagye_core, :visa_direct_req_opts, [])
end
