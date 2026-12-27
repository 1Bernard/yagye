defmodule YagyeCore.Payments.Adapters.CyberSourceAdapter do
  @moduledoc """
  CyberSource adapter for card-not-present payments via Microform (hosted fields).

  Uses CyberSource Flex Microform v2 — card number and CVC are captured in iframes
  hosted on CyberSource's domain, embedded on Yagye's checkout page. Card data
  never touches Yagye's servers, minimising PCI scope to SAQ-A.

  ## Authentication
  HTTP Signature with HMAC-SHA256. The shared_secret credential is base64-encoded
  and must be decoded before use as the HMAC key.

  ## charge/3 flow (two-phase, requires frontend cooperation)
  1. checkout_live calls create_flex_session/2 → captureContext JWT
  2. Frontend loads Microform JS with captureContext → renders card iframes on page
  3. Customer enters card details; frontend calls microform.createToken() → transientToken JWT
  4. Frontend posts transientToken in form; checkout_live puts it in payment.metadata
  5. checkout_live calls charge/3 with transient_token in payment.metadata
  6. POST /pts/v2/payments → AUTHORIZED / DECLINED / PENDING_AUTHENTICATION

  ## query_charge/2 status mapping
  - "AUTHORIZED"                → {:ok, %{provider_reference: id, auth_code: approval_code}}
  - "AUTHORIZED_PENDING_REVIEW" → {:pending, %{provider_reference: id}}  (fraud hold, keep polling)
  - "PENDING_AUTHENTICATION"    → {:pending, %{provider_reference: id}}  (3DS challenge required)
  - "DECLINED"                  → {:error, error_class: :definite_failure}
  - "INVALID_REQUEST"           → {:error, error_class: :definite_failure}
  - "REVERSED"                  → {:error, error_class: :definite_failure}

  ## Credentials (stored in provider_credentials.encrypted_payload)
  - "organization_id" — CyberSource merchant ID (v-c-merchant-id header)
  - "key_id"          — API key UUID
  - "shared_secret"   — base64-encoded HMAC-SHA256 signing key
  - "base_url"        — "https://apitest.cybersource.com" or "https://api.cybersource.com"
  """

  @behaviour YagyeCore.Payments.Providers.ProviderAdapter

  require Logger

  alias YagyeCore.Payments.Adapters.PspHttp
  alias YagyeCore.Payments.Schemas.{Payment, PaymentAttempt}

  @microform_path "/microform/v2/sessions"
  @payments_path "/pts/v2/payments"
  @default_base_url "https://apitest.cybersource.com"

  # ── Public (non-behaviour) ────────────────────────────────────────────────────

  @doc """
  Creates a Flex Microform session and returns a captureContext JWT string.

  Called by checkout_live before rendering the card form. The returned JWT is
  passed to the Microform JS library on the frontend to initialise the hosted
  card fields.

  `target_origins` must include the domain(s) where the checkout page is served
  so CyberSource can validate the form origin.
  """
  def create_flex_session(credential, target_origins \\ ["https://yagye.com"]) do
    body = %{
      "clientVersion" => "v2",
      "targetOrigins" => target_origins,
      "allowedCardNetworks" => ["VISA", "MASTERCARD", "AMEX"],
      "allowedPaymentTypes" => ["CARD"]
    }

    body_json = Jason.encode!(body)

    PspHttp.post(
      base_url(credential) <> @microform_path,
      [
        body: body_json,
        headers:
          post_auth_headers(@microform_path, body_json, credential) ++
            [{"Content-Type", "application/json"}],
        receive_timeout: 10_000
      ] ++ extra_req_opts()
    )
    |> case do
      {:ok, %Req.Response{status: 200, body: capture_context}} when is_binary(capture_context) ->
        {:ok, capture_context}

      {:ok, %Req.Response{status: 200, body: %{"captureContext" => ctx}}} when is_binary(ctx) ->
        {:ok, ctx}

      {:ok, %Req.Response{status: status, body: body}} ->
        Logger.warning("[cybersource] flex_session failed status=#{status} body=#{inspect(body)}")
        {:error, %{error_class: :retryable_error, response_code: "http_#{status}"}}

      {:error, %{reason: :timeout}} ->
        {:error, %{error_class: :indeterminate, response_code: "timeout"}}

      {:error, err} ->
        Logger.warning("[cybersource] flex_session network_error #{inspect(err)}")
        {:error, %{error_class: :indeterminate, response_code: "network_error"}}
    end
  end

  # ── charge/3 ─────────────────────────────────────────────────────────────────

  @impl true
  def charge(%Payment{method: "card"} = payment, %PaymentAttempt{} = attempt, credential) do
    case get_in(payment.metadata, ["transient_token"]) do
      nil ->
        {:error,
         %{
           error_class: :definite_failure,
           response_code: "missing_transient_token",
           response_message:
             "transient_token required in payment.metadata for CyberSource card payments"
         }}

      "" ->
        {:error,
         %{
           error_class: :definite_failure,
           response_code: "missing_transient_token",
           response_message:
             "transient_token required in payment.metadata for CyberSource card payments"
         }}

      transient_token ->
        do_charge(payment, attempt, transient_token, credential)
    end
  end

  def charge(%Payment{}, %PaymentAttempt{}, _credential) do
    {:error,
     %{
       error_class: :definite_failure,
       response_code: "method_not_supported",
       response_message: "CyberSource adapter only supports card payments"
     }}
  end

  # ── query_charge/2 ───────────────────────────────────────────────────────────

  @impl true
  def query_charge(%PaymentAttempt{provider_reference: payment_id} = _attempt, credential) do
    path = @payments_path <> "/" <> payment_id

    PspHttp.get(
      base_url(credential) <> path,
      [
        headers:
          get_auth_headers(path, credential) ++
            [{"Accept", "application/json"}],
        receive_timeout: 10_000
      ] ++ extra_req_opts()
    )
    |> translate_query_response()
  end

  # ── Private: charge flow ──────────────────────────────────────────────────────

  defp do_charge(payment, attempt, transient_token, credential) do
    body = %{
      "clientReferenceInformation" => %{"code" => attempt.idempotency_token},
      "processingInformation" => %{"commerceIndicator" => "internet"},
      "orderInformation" => %{
        "amountDetails" => %{
          "totalAmount" => format_amount(payment.amount),
          "currency" => payment.currency
        },
        "billTo" => bill_to(payment)
      },
      "tokenInformation" => %{"transientTokenJwt" => transient_token}
    }

    body_json = Jason.encode!(body)

    PspHttp.post(
      base_url(credential) <> @payments_path,
      [
        body: body_json,
        headers:
          post_auth_headers(@payments_path, body_json, credential) ++
            [{"Content-Type", "application/json"}, {"Accept", "application/json"}],
        receive_timeout: 15_000
      ] ++ extra_req_opts()
    )
    |> translate_charge_response()
  end

  defp bill_to(payment) do
    meta = payment.metadata || %{}

    %{
      "firstName" => meta["first_name"] || "Customer",
      "lastName" => meta["last_name"] || "Name",
      "address1" => meta["billing_address"] || "N/A",
      "locality" => meta["billing_city"] || "Accra",
      "country" => meta["billing_country"] || "GH",
      "email" => meta["email"] || "noreply@yagye.com",
      "phoneNumber" => meta["phone"] || "0000000000"
    }
  end

  defp format_amount(amount) do
    major = div(amount, 100)
    minor = rem(amount, 100)
    :io_lib.format("~w.~2..0w", [major, minor]) |> IO.iodata_to_binary()
  end

  # ── Response translators ──────────────────────────────────────────────────────

  defp translate_charge_response(
         {:ok,
          %Req.Response{status: 201, body: %{"id" => payment_id, "status" => "AUTHORIZED"} = body}}
       ) do
    auth_code = get_in(body, ["processorInformation", "approvalCode"])
    {:ok, %{provider_reference: payment_id, auth_code: auth_code}}
  end

  defp translate_charge_response(
         {:ok,
          %Req.Response{
            status: 201,
            body: %{"id" => payment_id, "status" => status}
          }}
       )
       when status in ["AUTHORIZED_PENDING_REVIEW", "PENDING_AUTHENTICATION"] do
    {:pending, %{provider_reference: payment_id}}
  end

  defp translate_charge_response(
         {:ok, %Req.Response{status: 201, body: %{"status" => "DECLINED"}}}
       ) do
    {:error, %{error_class: :definite_failure, response_code: "declined", response_message: nil}}
  end

  defp translate_charge_response({:ok, %Req.Response{status: 400, body: body}}) do
    {:error,
     %{
       error_class: :definite_failure,
       response_code: extract_reason(body),
       response_message: extract_message(body)
     }}
  end

  defp translate_charge_response({:ok, %Req.Response{status: 401}}) do
    {:error,
     %{error_class: :definite_failure, response_code: "auth_failed", response_message: nil}}
  end

  defp translate_charge_response({:ok, %Req.Response{status: status}}) when status >= 500 do
    {:error,
     %{error_class: :retryable_error, response_code: "http_#{status}", response_message: nil}}
  end

  defp translate_charge_response({:ok, %Req.Response{status: status}}) do
    {:error,
     %{error_class: :definite_failure, response_code: "http_#{status}", response_message: nil}}
  end

  defp translate_charge_response({:error, %{reason: :timeout}}) do
    {:error, %{error_class: :indeterminate, response_code: "timeout", response_message: nil}}
  end

  defp translate_charge_response({:error, _}) do
    {:error,
     %{error_class: :indeterminate, response_code: "network_error", response_message: nil}}
  end

  defp translate_query_response(
         {:ok,
          %Req.Response{status: 200, body: %{"id" => payment_id, "status" => "AUTHORIZED"} = body}}
       ) do
    auth_code = get_in(body, ["processorInformation", "approvalCode"])
    {:ok, %{provider_reference: payment_id, auth_code: auth_code}}
  end

  defp translate_query_response(
         {:ok,
          %Req.Response{
            status: 200,
            body: %{"id" => payment_id, "status" => status}
          }}
       )
       when status in ["AUTHORIZED_PENDING_REVIEW", "PENDING_AUTHENTICATION", "PENDING"] do
    {:pending, %{provider_reference: payment_id}}
  end

  defp translate_query_response({:ok, %Req.Response{status: 200, body: %{"status" => status}}})
       when status in ["DECLINED", "INVALID_REQUEST", "REVERSED"] do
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

  # ── HTTP Signature auth ────────────────────────────────────────────────────────

  defp post_auth_headers(path, body, credential) do
    org_id = credential["organization_id"]
    key_id = credential["key_id"]
    decoded_secret = Base.decode64!(credential["shared_secret"])
    host = host(credential)
    date = rfc7231_date()
    digest = "SHA-256=" <> Base.encode64(:crypto.hash(:sha256, body))

    signature_string =
      "host: #{host}\n" <>
        "date: #{date}\n" <>
        "request-target: post #{path}\n" <>
        "digest: #{digest}\n" <>
        "v-c-merchant-id: #{org_id}"

    signature =
      Base.encode64(:crypto.mac(:hmac, :sha256, decoded_secret, signature_string))

    authorization =
      ~s(Signature keyid="#{key_id}", algorithm="HmacSHA256", headers="host date request-target digest v-c-merchant-id", signature="#{signature}")

    [
      {"v-c-merchant-id", org_id},
      {"Date", date},
      {"Host", host},
      {"Digest", digest},
      {"Authorization", authorization}
    ]
  end

  defp get_auth_headers(path, credential) do
    org_id = credential["organization_id"]
    key_id = credential["key_id"]
    decoded_secret = Base.decode64!(credential["shared_secret"])
    host = host(credential)
    date = rfc7231_date()

    signature_string =
      "host: #{host}\n" <>
        "date: #{date}\n" <>
        "request-target: get #{path}\n" <>
        "v-c-merchant-id: #{org_id}"

    signature =
      Base.encode64(:crypto.mac(:hmac, :sha256, decoded_secret, signature_string))

    authorization =
      ~s(Signature keyid="#{key_id}", algorithm="HmacSHA256", headers="host date request-target v-c-merchant-id", signature="#{signature}")

    [
      {"v-c-merchant-id", org_id},
      {"Date", date},
      {"Host", host},
      {"Authorization", authorization}
    ]
  end

  defp host(credential) do
    credential
    |> base_url()
    |> URI.parse()
    |> Map.get(:host)
  end

  defp base_url(%{"base_url" => url}) when is_binary(url) and url != "", do: url
  defp base_url(_), do: @default_base_url

  defp rfc7231_date do
    Calendar.strftime(DateTime.utc_now(), "%a, %d %b %Y %H:%M:%S GMT")
  end

  defp extract_reason(%{"errorInformation" => %{"reason" => reason}}) when is_binary(reason),
    do: "cybersource_" <> String.downcase(reason)

  defp extract_reason(%{"status" => status}) when is_binary(status),
    do: "cybersource_" <> String.downcase(status)

  defp extract_reason(_), do: "invalid_request"

  defp extract_message(%{"errorInformation" => %{"message" => msg}}) when is_binary(msg), do: msg
  defp extract_message(%{"message" => msg}) when is_binary(msg), do: msg
  defp extract_message(_), do: nil

  defp extra_req_opts, do: Application.get_env(:yagye_core, :cybersource_req_opts, [])
end
