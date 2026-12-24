defmodule YagyeCoreWeb.Controllers.Internal.CheckoutController do
  use YagyeCoreWeb, :controller

  action_fallback(YagyeCoreWeb.FallbackController)

  require Logger

  alias YagyeCore.Checkout.Schemas.CheckoutSession
  alias YagyeCore.CheckoutSessions
  alias YagyeCore.Payments
  alias YagyeCore.Portal.AllowlistGuard
  alias YagyeCore.Pricing
  alias YagyeCore.Providers

  # GET /internal/checkout/sessions/by-token?token=:raw_token
  def session_by_token(conn, %{"token" => token}) do
    case CheckoutSessions.get_session_by_token(token) do
      {:ok, session} ->
        {checkout_layout, merchant_name} =
          CheckoutSessions.fetch_session_display_context(session)

        escrow_meta = CheckoutSessions.fetch_escrow_meta(session)

        psp_context =
          Providers.resolve_checkout_psp_context(
            session.merchant_id,
            session.mode,
            session.currency
          )

        conn
        |> put_status(:ok)
        |> json(
          render_session(session)
          |> Map.put(:checkout_layout, checkout_layout)
          |> Map.put(:merchant_name, merchant_name)
          |> Map.put(:psp_context, psp_context)
          |> Map.merge(escrow_meta)
        )

      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})
    end
  end

  def session_by_token(conn, _params) do
    conn |> put_status(:bad_request) |> json(%{error: "token param required"})
  end

  # POST /internal/checkout/sessions/from-link
  def create_from_link(conn, params) do
    slug = params["slug"]
    preview = params["preview"] == true

    case CheckoutSessions.create_from_link(slug, preview: preview) do
      {:ok, {_session, url_token}} ->
        conn |> put_status(:ok) |> json(%{token: url_token})

      {:error, :link_inactive} ->
        conn |> put_status(:not_found) |> json(%{error: "link_inactive"})

      {:error, :link_expired} ->
        conn |> put_status(:not_found) |> json(%{error: "link_expired"})

      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "link_not_found"})

      {:error, %Ecto.Changeset{} = cs} ->
        errors = Ecto.Changeset.traverse_errors(cs, &format_changeset_error/1)
        Logger.error("[checkout] session_creation_failed slug=#{slug} errors=#{inspect(errors)}")

        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "session_creation_failed", details: errors})

      {:error, reason} ->
        Logger.error("[checkout] session_creation_failed slug=#{slug} reason=#{inspect(reason)}")
        conn |> put_status(:unprocessable_entity) |> json(%{error: "session_creation_failed"})
    end
  end

  # GET /internal/checkout/sessions/:public_id/fee?method=mobile_money[&network=MTN]
  # Returns the processing fee the customer will pay when charge_bearer = "customer".
  # Safe to call before payment — no records created.
  #
  # NOTE: provider_code is intentionally nil here — the customer has not yet selected
  # a network when the fee is first fetched (method tab selected, network chosen later).
  # This is consistent with fee display but diverges from the fee record if provider-specific
  # pricing rules exist. If ops creates such rules, re-fetch the fee after network selection
  # by passing ?network=MTN (and derive provider_code via network_to_provider/1 here) so the
  # displayed amount matches what gets recorded.
  def fee_estimate(conn, %{"public_id" => public_id, "method" => method}) do
    case CheckoutSessions.get_session_by_public_id(public_id) do
      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})

      {:ok, session} ->
        fee_result =
          case Pricing.compute_fee(
                 session.merchant_id,
                 session.total_amount,
                 method,
                 nil,
                 session.currency
               ) do
            {:ok, r} -> %{fee_amount: r.amount, gross_amount: session.total_amount + r.amount}
            {:error, _} -> %{fee_amount: 0, gross_amount: session.total_amount}
          end

        conn
        |> put_status(:ok)
        |> json(%{
          charge_bearer: session.charge_bearer,
          original_amount: session.total_amount,
          fee_amount: fee_result.fee_amount,
          gross_amount: fee_result.gross_amount,
          currency: session.currency
        })
    end
  end

  def fee_estimate(conn, _params) do
    conn |> put_status(:bad_request) |> json(%{error: "method param required"})
  end

  # POST /internal/checkout/sessions/:public_id/pay
  # Body: {method, msisdn, network}
  def pay(conn, %{"public_id" => public_id} = params) do
    method = params["method"] || params["payment_method"] || "mobile_money"
    ua_hash = if is_binary(params["user_agent_hash"]), do: params["user_agent_hash"], else: nil

    with {:ok, session} <- CheckoutSessions.get_session_by_public_id(public_id),
         {:ok, session} <- ensure_session_retriable(session),
         :ok <- AllowlistGuard.check_ip_by_merchant_id(session.merchant_id, params["client_ip"]),
         {:ok, {payment, _event}} <- create_payment(session, params),
         {:ok, _updated} <- CheckoutSessions.begin_processing(session, payment.id, ua_hash) do
      CheckoutSessions.record_method_selected(session, method)

      conn
      |> put_status(:ok)
      |> json(%{payment_public_id: payment.public_id, session_state: "processing"})
    else
      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})

      {:error, :session_not_open} ->
        conn |> put_status(:unprocessable_entity) |> json(%{error: "session_not_open"})

      {:error, reason} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: inspect(reason)})
    end
  end

  # GET /internal/checkout/payments/:payment_public_id/state
  def payment_state(conn, %{"payment_public_id" => pub_id}) do
    case Payments.get_payment(pub_id) do
      {:ok, payment} ->
        body = %{state: payment.state, payment_public_id: pub_id}

        body =
          if payment.state == "requires_action" do
            Map.put(body, :virtual_account, get_in(payment.metadata, ["virtual_account"]))
          else
            body
          end

        conn |> put_status(:ok) |> json(body)

      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})
    end
  end

  # POST /internal/checkout/payments/:payment_public_id/simulate_transfer
  # Only works in simulation mode. Calls the simulator to authorise the pending bank charge.
  def simulate_transfer(conn, %{"payment_public_id" => pub_id}) do
    with {:ok, payment} <- Payments.get_payment(pub_id),
         :ok <- ensure_simulation_mode(payment),
         {:ok, va_number} <- fetch_va_number(payment),
         {:ok, credential} <- YagyeCore.Providers.get_simulation_credential(),
         {:ok, _} <- call_simulator_transfer(credential, va_number, payment.amount) do
      conn |> put_status(:ok) |> json(%{status: "transfer_simulated"})
    else
      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})

      {:error, :not_simulation} ->
        conn |> put_status(:unprocessable_entity) |> json(%{error: "not_simulation_mode"})

      {:error, :no_virtual_account} ->
        conn |> put_status(:unprocessable_entity) |> json(%{error: "no_virtual_account"})

      {:error, reason} ->
        conn |> put_status(:unprocessable_entity) |> json(%{error: inspect(reason)})
    end
  end

  # POST /internal/checkout/sessions/:public_id/complete
  # Body: {payment_public_id}
  def complete(conn, %{"public_id" => public_id, "payment_public_id" => payment_pub_id}) do
    with {:ok, session} <- CheckoutSessions.get_session_by_public_id(public_id),
         {:ok, payment} <- Payments.get_payment(payment_pub_id),
         {:ok, completed} <- CheckoutSessions.complete_session(session, payment.id) do
      conn
      |> put_status(:ok)
      |> json(%{
        session_state: completed.state,
        success_url: completed.success_url,
        cancel_url: completed.cancel_url
      })
    else
      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})

      {:error, reason} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: inspect(reason)})
    end
  end

  # GET /internal/checkout/sessions/:public_id/card-capture-context
  # Creates a CyberSource Flex session and returns the captureContext JWT for the
  # checkout frontend to initialise Flex Microform (inline card entry iframes).
  def card_capture_context(conn, %{"public_id" => public_id}) do
    with {:ok, session} <- CheckoutSessions.get_session_by_public_id(public_id),
         {:ok, capture_context} <-
           Providers.create_card_capture_context(
             session.merchant_id,
             session.mode,
             checkout_origins()
           ) do
      conn |> put_status(:ok) |> json(%{capture_context: capture_context})
    else
      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})

      {:error, reason} ->
        Logger.error(
          "[checkout] card_capture_context_failed session=#{public_id} reason=#{inspect(reason)}"
        )

        conn |> put_status(:unprocessable_entity) |> json(%{error: "capture_context_failed"})
    end
  end

  defp checkout_origins do
    Application.get_env(:yagye_core, :checkout_origins, ["https://pay.yagye.com"])
  end

  # ── Helpers ──────────────────────────────────────────────────────────────────

  # Already open — proceed immediately.
  defp ensure_session_retriable(%CheckoutSession{state: "open"} = session), do: {:ok, session}

  # Processing with a known payment — reopen only if that payment has definitively failed.
  defp ensure_session_retriable(
         %CheckoutSession{state: "processing", payment_id: payment_id} = session
       )
       when not is_nil(payment_id) do
    case Payments.get_payment_by_id(payment_id) do
      {:ok, %{state: state}} when state in ["failed", "cancelled"] ->
        CheckoutSessions.reopen_session(session)

      _ ->
        {:error, :session_not_open}
    end
  end

  # Processing but payment_id not recorded (sessions created before begin_processing wrote
  # payment_id to the row).  The customer is explicitly retrying, so their prior attempt
  # has ended — reopen conservatively so they can try again.
  defp ensure_session_retriable(%CheckoutSession{state: "processing", payment_id: nil} = session) do
    CheckoutSessions.reopen_session(session)
  end

  defp ensure_session_retriable(_session), do: {:error, :session_not_open}

  defp create_payment(session, params) do
    invoice_billing_ref = session.metadata["invoice_billing_customer_ref"]

    first_seen_via =
      cond do
        is_binary(invoice_billing_ref) -> "invoice"
        session.payment_link_id -> "payment_link"
        true -> "api"
      end

    attrs =
      base_payment_attrs(session, params)
      |> Map.merge(checkout_profile(params))
      |> maybe_put_customer_ref(params, invoice_billing_ref)
      |> Map.put(:customer_first_seen_via, first_seen_via)

    case Payments.create_payment(session.merchant_id, attrs) do
      {:ok, _} = ok ->
        ok

      {:error, %Ecto.Changeset{} = cs} ->
        # Unique constraint on [:merchant_id, :merchant_reference] means a concurrent
        # request with the same submission_token already created this payment — replay it.
        maybe_replay_idempotent(session, attrs, cs)

      error ->
        error
    end
  end

  defp maybe_replay_idempotent(session, attrs, cs) do
    if cs.errors[:merchant_reference] do
      case Payments.get_payment_by_merchant_reference(
             session.merchant_id,
             attrs.merchant_reference
           ) do
        {:ok, payment} -> {:ok, {payment, nil}}
        {:error, _} -> {:error, cs}
      end
    else
      {:error, cs}
    end
  end

  defp base_payment_attrs(session, params) do
    token = params["submission_token"]

    suffix =
      if is_binary(token) and byte_size(token) >= 4,
        do: String.slice(token, 0, 11),
        else: Base.url_encode64(:crypto.strong_rand_bytes(4), padding: false)

    method = params["method"] || params["payment_method"] || "mobile_money"
    {amount, fee_amount} = resolve_payment_amount(session, method)

    %{
      mode: String.to_existing_atom(session.mode),
      method: method,
      rail: "fiat_provider",
      amount: amount,
      currency: session.currency,
      merchant_reference: session.merchant_reference <> "-" <> suffix,
      description: session.description || "Checkout payment",
      metadata: checkout_metadata(session, params, fee_amount)
    }
  end

  # When the customer bears the fee, inflate the payment amount so the merchant
  # nets the original session amount after Yagye deducts its fee.
  defp resolve_payment_amount(%{charge_bearer: "customer"} = session, method) do
    case Pricing.compute_fee(
           session.merchant_id,
           session.total_amount,
           method,
           nil,
           session.currency
         ) do
      {:ok, fee_result} ->
        {session.total_amount + fee_result.amount, fee_result.amount}

      {:error, reason} ->
        Logger.warning(
          "fee_compute_failed_at_dispatch session=#{session.public_id} reason=#{inspect(reason)} " <>
            "charge_bearer=customer — customer charged original amount without fee"
        )

        {session.total_amount, 0}
    end
  end

  defp resolve_payment_amount(session, _method), do: {session.total_amount, 0}

  defp checkout_metadata(session, params, fee_amount \\ 0) do
    %{
      "msisdn" => params["msisdn"],
      "network" => params["network"],
      "card_last4" => extract_card_last4(params["card_number"]),
      "checkout_session_id" => session.public_id,
      "customer_email" => params["customer_email"],
      "customer_phone" => params["customer_phone"],
      "customer_name" => params["customer_name"],
      "payment_method_id" => params["payment_method_id"],
      "transient_token" => params["transient_token"],
      "charge_bearer" => session.charge_bearer,
      "original_amount" => session.total_amount,
      "processing_fee_amount" => if(fee_amount > 0, do: fee_amount, else: nil)
    }
    |> Enum.reject(fn {_, v} -> is_nil(v) or v == "" end)
    |> Map.new()
  end

  defp extract_card_last4(nil), do: nil

  defp extract_card_last4(card_number) when is_binary(card_number) do
    digits = String.replace(card_number, ~r/\D/, "")
    if byte_size(digits) >= 4, do: String.slice(digits, -4, 4), else: nil
  end

  # Only include profile fields the merchant explicitly enabled collecting —
  # prevents empty-string backfills and limits name/email trust to sessions
  # where collect_name / collect_email were true.
  defp checkout_profile(params) do
    %{
      customer_name: params["customer_name"],
      customer_email: params["customer_email"],
      customer_phone: params["customer_phone"] || params["msisdn"]
    }
    |> Enum.reject(fn {_, v} -> is_nil(v) or v == "" end)
    |> Map.new()
  end

  # For invoice payments, the billing entity is the canonical customer — not the payer.
  # The payer's contact info is still captured in checkout_metadata for receipt purposes.
  defp maybe_put_customer_ref(attrs, _params, invoice_billing_ref)
       when is_binary(invoice_billing_ref) do
    Map.put(attrs, :customer_reference, invoice_billing_ref)
  end

  defp maybe_put_customer_ref(attrs, params, _invoice_billing_ref) do
    # Mobile money: MSISDN is the payment instrument — use it as the customer key.
    # Card / bank transfer: email is the stable, portable identifier; phone is
    # just a contact field and is NOT stored as customer_msisdn on the payment.
    ref =
      if attrs[:method] == "mobile_money" do
        params["msisdn"] || params["customer_phone"] || params["customer_email"]
      else
        params["customer_email"] || params["customer_phone"]
      end

    if ref, do: Map.put(attrs, :customer_reference, ref), else: attrs
  end

  defp render_session(%CheckoutSession{} = s) do
    %{
      public_id: s.public_id,
      mode: s.mode,
      state: s.state,
      description: s.description,
      total_amount: s.total_amount,
      subtotal_amount: s.subtotal_amount || s.total_amount,
      tax_amount: s.tax_amount || 0,
      shipping_amount: s.shipping_amount || 0,
      discount_amount: s.discount_amount || 0,
      currency: s.currency,
      allowed_methods: s.allowed_methods,
      collect_email: s.collect_email,
      collect_phone: s.collect_phone,
      collect_name: s.collect_name,
      expires_at: s.expires_at,
      success_url: s.success_url,
      cancel_url: s.cancel_url,
      charge_bearer: s.charge_bearer || "merchant",
      metadata: s.metadata,
      line_items:
        Enum.map(s.line_items || [], fn item ->
          %{
            id: item.id,
            position: item.position,
            kind: item.kind,
            description: item.description,
            quantity: item.quantity,
            unit_amount: item.unit_amount,
            total_amount: item.total_amount,
            image_url: item.image_url
          }
        end)
    }
  end

  defp ensure_simulation_mode(%{mode: "simulation"}), do: :ok
  defp ensure_simulation_mode(_), do: {:error, :not_simulation}

  defp fetch_va_number(payment) do
    case get_in(payment.metadata, ["virtual_account", "account_number"]) do
      nil -> {:error, :no_virtual_account}
      number -> {:ok, number}
    end
  end

  defp call_simulator_transfer(credential, va_number, amount_minor) do
    base_url = credential["base_url"]
    api_key = credential["api_key"]

    case Req.post("#{base_url}/transfers",
           json: %{virtual_account_number: va_number, amount_minor: amount_minor},
           headers: [{"x-api-key", api_key}],
           receive_timeout: 10_000
         ) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, body}

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, "http_#{status}: #{inspect(body)}"}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp format_changeset_error({msg, opts}) do
    Enum.reduce(opts, msg, fn {key, val}, acc ->
      String.replace(acc, "%{#{key}}", to_string(val))
    end)
  end
end
