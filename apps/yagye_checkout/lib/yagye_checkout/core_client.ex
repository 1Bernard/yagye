defmodule YagyeCheckout.CoreClient do
  @moduledoc false

  defp base_url, do: Application.fetch_env!(:yagye_checkout, :core_base_url)
  defp service_token, do: Application.fetch_env!(:yagye_checkout, :core_service_token)
  defp auth_headers,
    do: [{"x-service-name", "checkout"}, {"x-service-token", service_token()}]

  @doc "Fetches a checkout session by raw URL token."
  def get_session(raw_token) do
    get("/internal/checkout/sessions/by-token?token=#{URI.encode_www_form(raw_token)}")
  end

  @doc "Fetches public invoice data for the customer-facing invoice view."
  def get_invoice_view(public_id) do
    get("/internal/invoices/#{URI.encode_www_form(public_id)}/view")
  end

  @doc "Fetches receipt data for the customer-facing receipt page."
  def get_receipt(public_id) do
    get("/internal/payments/#{URI.encode_www_form(public_id)}/receipt")
  end

  @doc "Creates a checkout session from a payment link slug. Returns token for redirect."
  def create_session_from_link(slug, opts \\ []) do
    body = %{slug: slug}
    body = if Keyword.get(opts, :preview, false), do: Map.put(body, :preview, true), else: body
    post("/internal/checkout/sessions/from-link", body)
  end

  @doc "Creates a CyberSource Flex session and returns the captureContext JWT for Microform init."
  def get_card_capture_context(session_public_id) do
    get("/internal/checkout/sessions/#{session_public_id}/card-capture-context")
  end

  @doc "Fetches the processing fee for a session + method combination. Safe — no records created."
  def fee_estimate(session_public_id, method) do
    get("/internal/checkout/sessions/#{session_public_id}/fee?method=#{URI.encode_www_form(method)}")
  end

  @doc "Submits payment details for a checkout session. Returns payment_public_id."
  def pay_session(session_public_id, attrs) do
    post("/internal/checkout/sessions/#{session_public_id}/pay", attrs)
  end

  @doc "Polls the state of a payment."
  def get_payment_state(payment_public_id) do
    get("/internal/checkout/payments/#{payment_public_id}/state")
  end

  @doc "Triggers a simulated bank transfer for the given payment (simulation mode only)."
  def simulate_bank_transfer(payment_public_id) do
    post("/internal/checkout/payments/#{payment_public_id}/simulate_transfer", %{})
  end

  @doc "Marks a checkout session as completed once payment succeeds."
  def complete_session(session_public_id, payment_public_id) do
    post("/internal/checkout/sessions/#{session_public_id}/complete", %{
      payment_public_id: payment_public_id
    })
  end

  @doc "Fetches the escrow hold for a payment by its hold public_id."
  def get_escrow_hold(hold_public_id) do
    get("/internal/escrow/holds/#{hold_public_id}")
  end

  @doc "Buyer confirms receipt — releases escrow funds to the merchant."
  def confirm_escrow_receipt(hold_public_id) do
    post("/internal/escrow/holds/#{hold_public_id}/confirm-release", %{})
  end

  @doc "Buyer opens a dispute on an escrow hold."
  def open_escrow_dispute(hold_public_id, note) do
    post("/internal/escrow/holds/#{hold_public_id}/open-dispute", %{actor: "buyer", note: note})
  end

  # ── HTTP helpers ─────────────────────────────────────────────────────────────

  defp get(path) do
    case Req.get(base_url() <> path,
           headers: auth_headers(),
           receive_timeout: 8_000
         ) do
      {:ok, %Req.Response{status: 200, body: body}} -> {:ok, body}
      {:ok, %Req.Response{status: 404}} -> {:error, :not_found}
      {:ok, %Req.Response{status: 422, body: body}} -> {:error, body}
      {:ok, %Req.Response{status: _}} -> {:error, :unexpected}
      {:error, _} -> {:error, :network_error}
    end
  end

  defp post(path, body) do
    case Req.post(base_url() <> path,
           json: body,
           headers: auth_headers(),
           receive_timeout: 8_000
         ) do
      {:ok, %Req.Response{status: 200, body: body}} -> {:ok, body}
      {:ok, %Req.Response{status: 404}} -> {:error, :not_found}
      {:ok, %Req.Response{status: 422, body: body}} -> {:error, body}
      {:ok, %Req.Response{status: _}} -> {:error, :unexpected}
      {:error, _} -> {:error, :network_error}
    end
  end
end
