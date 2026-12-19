# frozen_string_literal: true

# Faraday wrapper for all portal → Core HTTP calls.
#
# Auth:   X-Service-Token shared secret (CORE_PORTAL_SERVICE_SECRET env var).
# Traces: Forwards the W3C traceparent header so Core's OTel spans are
#         children of the portal request span — one end-to-end trace.
# Errors: All non-2xx responses are mapped to Result structs. Never raises.
class CoreApiClient
  Result = Struct.new(:success?, :body, :error_code, :error_message, keyword_init: true)

  TIMEOUT_SECONDS = 10

  def initialize
    @conn = Faraday.new(url: base_url) do |f|
      f.request  :json
      f.response :json, content_type: /\bjson$/
      f.request  :retry, max: 2, interval: 0.3,
                         retry_statuses: [ 429, 502, 503, 504 ],
                         exceptions:     [ Faraday::TooManyRequestsError ]
      f.adapter  Faraday.default_adapter
      f.options.timeout      = TIMEOUT_SECONDS
      f.options.open_timeout = 5
    end
  end

  # ── KYB / internal ────────────────────────────────────────────────────────

  # POST /internal/applications/:code/start-review
  def start_application_review(application_code, reviewed_by:)
    post("/internal/applications/#{application_code}/start-review",
         { reviewed_by: reviewed_by })
  end

  # POST /internal/applications/:code/approve
  def approve_application(application_code, approved_by:)
    post("/internal/applications/#{application_code}/approve",
         { approved_by: approved_by })
  end

  # POST /internal/applications/:code/reject
  def reject_application(application_code, rejected_by:, reason:)
    post("/internal/applications/#{application_code}/reject",
         { rejected_by: rejected_by, reason: reason })
  end

  # ── Sales leads ────────────────────────────────────────────────────────────

  # POST /internal/leads
  def create_lead(attrs)
    post("/internal/leads", attrs)
  end

  # GET /internal/leads
  def list_leads(status: nil, limit: 50)
    get("/internal/leads", { status: status, limit: limit }.compact)
  end

  # ── Payments ───────────────────────────────────────────────────────────────

  # POST /internal/payments/:id/refunds
  def create_refund(payment_id, amount:, reason:, initiated_by:)
    post("/internal/payments/#{payment_id}/refunds",
         { amount: amount, reason: reason, initiated_by: initiated_by })
  end

  # GET /internal/refunds/pending
  def list_pending_refunds(limit: 50)
    get("/internal/refunds/pending", { limit: limit })
  end

  # POST /internal/refunds/:id/approve
  def approve_refund(refund_id, approved_by:, reason: nil)
    post("/internal/refunds/#{refund_id}/approve",
         { approved_by: approved_by, reason: reason }.compact)
  end

  # POST /internal/refunds/:id/reject
  def reject_refund(refund_id, rejected_by:, reason:)
    post("/internal/refunds/#{refund_id}/reject",
         { rejected_by: rejected_by, reason: reason })
  end

  # GET /internal/payments/:id/events
  def get_payment_events(payment_id)
    get("/internal/payments/#{payment_id}/events")
  end

  # GET /internal/payments/:public_id/reserve-hold
  def get_payment_reserve_hold(payment_public_id)
    get("/internal/payments/#{payment_public_id}/reserve-hold")
  end

  # ── Payouts (ops-initiated) ────────────────────────────────────────────────

  # POST /internal/merchants/:merchant_code/payouts
  # Called by portal after ops approves a payout request (maker-checker enforced in portal).
  def create_internal_payout(merchant_code:, amount:, currency:, mode:, requested_by:, approved_by:, destination_id: nil)
    post("/internal/merchants/#{merchant_code}/payouts",
         { amount: amount, currency: currency, mode: mode,
           requested_by: requested_by, approved_by: approved_by,
           destination_id: destination_id }.compact)
  end

  # POST /internal/merchants/:merchant_code/payouts (disbursement to a payout recipient)
  def create_disbursement(merchant_code:, recipient_id:, amount:, currency:, mode:, initiated_by:)
    post("/internal/merchants/#{merchant_code}/payouts",
         { recipient_id: recipient_id, amount: amount, currency: currency,
           mode: mode, requested_by: initiated_by })
  end

  # GET /internal/payouts/ledger-gaps
  def list_payout_ledger_gaps(mode: nil, limit: 100)
    get("/internal/payouts/ledger-gaps", { mode: mode, limit: limit }.compact)
  end

  # ── Payout recipients (merchant third-party payees) ─────────────────────────

  # GET /internal/merchants/:merchant_code/payout-recipients
  def list_payout_recipients(merchant_code)
    get("/internal/merchants/#{merchant_code}/payout-recipients")
  end

  # POST /internal/merchants/:merchant_code/payout-recipients
  def create_payout_recipient(merchant_code, attrs)
    post("/internal/merchants/#{merchant_code}/payout-recipients", attrs)
  end

  # DELETE /internal/merchants/:merchant_code/payout-recipients/:id
  def deactivate_payout_recipient(merchant_code, id)
    delete("/internal/merchants/#{merchant_code}/payout-recipients/#{id}", {})
  end

  # PATCH /internal/merchants/:merchant_code/payout-recipients/:id
  def update_payout_recipient(merchant_code, id, attrs)
    patch("/internal/merchants/#{merchant_code}/payout-recipients/#{id}", attrs)
  end

  # POST /internal/merchants/:merchant_code/payout-recipients/:id/enable
  def enable_payout_recipient(merchant_code, id)
    post("/internal/merchants/#{merchant_code}/payout-recipients/#{id}/enable", {})
  end

  # POST /internal/merchants/:merchant_code/payout-recipients/:id/disable
  def disable_payout_recipient(merchant_code, id)
    post("/internal/merchants/#{merchant_code}/payout-recipients/#{id}/disable", {})
  end

  # ── API keys ───────────────────────────────────────────────────────────────

  # POST /internal/merchant-registrations
  # Creates a merchant in test mode + issues the first test API key in one call.
  # Returns Result with body containing merchant_code, merchant_name, test_api_key, key_id.
  def register_merchant(business_name:, country:, owner_email:)
    post("/internal/merchant-registrations", {
      business_name: business_name,
      country:       country,
      owner_email:   owner_email
    })
  end

  # POST /internal/merchants/:code/keys
  # Uses service-token auth — safe to call before the merchant has any API keys.
  def create_api_key(merchant_code:, label:, mode:, scopes: [], created_by:)
    post("/internal/merchants/#{merchant_code}/keys",
         { label: label, mode: mode, scopes: scopes, created_by: created_by })
  end

  # GET /internal/merchants/:code/keys/:key_id/reveal
  def reveal_api_key(merchant_code, key_id)
    get("/internal/merchants/#{merchant_code}/keys/#{key_id}/reveal")
  end

  # DELETE /internal/merchants/:code/keys/:key_id
  def revoke_api_key(key_id, revoked_by:, merchant_code: nil)
    if merchant_code.present?
      delete("/internal/merchants/#{merchant_code}/keys/#{key_id}", { revoked_by: revoked_by })
    else
      delete("/v1/keys/#{key_id}", { revoked_by: revoked_by })
    end
  end

  # ── Webhooks ───────────────────────────────────────────────────────────────

  # GET /internal/merchants/:merchant_code/webhook-endpoints/:endpoint_id/reveal
  def reveal_webhook_secret(merchant_code, endpoint_id)
    get("/internal/merchants/#{merchant_code}/webhook-endpoints/#{endpoint_id}/reveal")
  end

  # POST /internal/merchants/:merchant_code/webhook-endpoints
  def create_webhook_endpoint(merchant_code:, url:, subscribed_events:, mode:)
    post("/internal/merchants/#{merchant_code}/webhook-endpoints",
         { url: url, subscribed_events: subscribed_events, mode: mode })
  end

  # PATCH /internal/merchants/:merchant_code/webhook-endpoints/:endpoint_id
  def update_webhook_endpoint(merchant_code:, endpoint_id:, url:, subscribed_events:, active:)
    patch("/internal/merchants/#{merchant_code}/webhook-endpoints/#{endpoint_id}",
          { url: url, subscribed_events: subscribed_events, active: active })
  end

  # DELETE /internal/merchants/:merchant_code/webhook-endpoints/:endpoint_id
  def deregister_webhook_endpoint(merchant_code:, endpoint_id:)
    delete("/internal/merchants/#{merchant_code}/webhook-endpoints/#{endpoint_id}", {})
  end

  # POST /internal/merchants/:merchant_code/webhook-endpoints/:endpoint_id/test
  def test_webhook_endpoint(merchant_code:, endpoint_id:)
    post("/internal/merchants/#{merchant_code}/webhook-endpoints/#{endpoint_id}/test", {})
  end

  # POST /internal/webhook-deliveries/retry (portal → core service token)
  def retry_webhook_delivery(endpoint_id:, event_id:, event_type:, attempt:, body:)
    post("/internal/webhook-deliveries/retry",
         { endpoint_id: endpoint_id, event_id: event_id,
           event_type: event_type, attempt: attempt, body: body })
  end

  # ── Routing configurations ─────────────────────────────────────────────────

  def list_routing_configurations(scope: "platform", merchant_code: nil)
    qs = { scope: scope }
    qs[:merchant_code] = merchant_code if merchant_code
    get("/internal/routing-configurations?#{URI.encode_www_form(qs.transform_keys(&:to_s))}")
  end

  def get_routing_configuration(id)
    get("/internal/routing-configurations/#{id}")
  end

  def create_routing_configuration(name:, scope: "platform", description: nil, graph_payload:,
                                   merchant_id: nil)
    post("/internal/routing-configurations",
         { name: name, scope: scope, description: description,
           graph_payload: graph_payload, merchant_id: merchant_id }.compact)
  end

  # ── Provider connections (merchant PSP management — Model B) ──────────────

  # GET /internal/merchants/:merchant_code/provider-connections
  def list_provider_connections(merchant_code)
    get("/internal/merchants/#{merchant_code}/provider-connections")
  end

  # POST /internal/merchants/:merchant_code/provider-connections
  # attrs: { provider_code, mode, priority, enabled_methods, api_key, secret_key, base_url }
  def create_provider_connection(merchant_code, attrs)
    post("/internal/merchants/#{merchant_code}/provider-connections", attrs)
  end

  # PATCH /internal/provider-connections/:id
  # attrs: { priority, status, enabled_methods }
  def update_provider_connection(connection_id, attrs)
    patch("/internal/provider-connections/#{connection_id}", attrs)
  end

  # POST /internal/provider-connections/:id/deactivate
  def deactivate_provider_connection(connection_id)
    post("/internal/provider-connections/#{connection_id}/deactivate", {})
  end

  def update_routing_configuration(id, name:, description: nil, graph_payload:)
    patch("/internal/routing-configurations/#{id}",
          { name: name, description: description, graph_payload: graph_payload })
  end

  def activate_routing_configuration(id)
    post("/internal/routing-configurations/#{id}/publish", {})
  end

  # ── Invoices (P13) ────────────────────────────────────────────────────────

  # GET /internal/merchants/:code/invoices
  def list_invoices(merchant_code:, state: nil, starting_after: nil)
    query = { merchant_code: merchant_code }
    query[:state]          = state          if state
    query[:starting_after] = starting_after if starting_after
    get("/internal/merchants/#{merchant_code}/invoices?#{URI.encode_www_form(query.transform_keys(&:to_s))}")
  end

  # GET /internal/invoices/:id
  def get_invoice(public_id)
    get("/internal/invoices/#{public_id}")
  end

  # GET /internal/payment-links/:id
  def get_payment_link(public_id)
    get("/internal/payment-links/#{public_id}")
  end

  # POST /internal/payment-links/:id/deactivate
  def deactivate_payment_link(public_id)
    post("/internal/payment-links/#{public_id}/deactivate", {})
  end

  # PATCH /internal/payment-links/:id
  def update_payment_link(public_id, merchant_code:, **attrs)
    patch("/internal/payment-links/#{public_id}", attrs.merge(merchant_code: merchant_code))
  end

  # POST /internal/invoices
  def create_invoice(merchant_code:, **attrs)
    post("/internal/invoices", attrs.merge(merchant_code: merchant_code))
  end

  # PATCH /internal/invoices/:id  (draft only)
  def update_invoice(public_id, attrs = {})
    patch("/internal/invoices/#{public_id}", attrs)
  end

  # POST /internal/invoices/:id/issue
  # payment_config: { allowed_methods: [], collect_email:, collect_phone:, collect_name: }
  def issue_invoice(public_id, payment_config = {})
    post("/internal/invoices/#{public_id}/issue", payment_config)
  end

  # POST /internal/invoices/:id/void
  def void_invoice(public_id)
    post("/internal/invoices/#{public_id}/void", {})
  end

  # POST /internal/invoices/presign-pdf
  def presign_invoice_pdf(merchant_code:)
    post("/internal/invoices/presign-pdf", { merchant_code: merchant_code })
  end

  # POST /internal/invoices/pdf-view-url
  def invoice_pdf_view_url(s3_key:)
    post("/internal/invoices/pdf-view-url", { s3_key: s3_key })
  end


  # ── Checkout Sessions (P16) ───────────────────────────────────────────────

  # GET /internal/merchants/:code/checkout-sessions
  def list_checkout_sessions(merchant_code:, state: nil, payment_link_id: nil,
                             starting_after: nil, limit: nil)
    query = { merchant_code: merchant_code }
    query[:state]           = state           if state
    query[:payment_link_id] = payment_link_id if payment_link_id
    query[:starting_after]  = starting_after  if starting_after
    query[:limit]           = limit           if limit
    get("/internal/merchants/#{merchant_code}/checkout-sessions?#{URI.encode_www_form(query.transform_keys(&:to_s))}")
  end

  # GET /internal/merchants/:code/checkout-sessions/stats
  def get_checkout_session_stats(merchant_code)
    get("/internal/merchants/#{merchant_code}/checkout-sessions/stats")
  end

  # GET /internal/checkout-sessions/:id
  def get_checkout_session(public_id)
    get("/internal/checkout-sessions/#{public_id}")
  end

  # ── Payment links (P16) ───────────────────────────────────────────────────

  def list_payment_links(merchant_code:, starting_after: nil)
    query = { merchant_code: merchant_code }
    query[:starting_after] = starting_after if starting_after
    get("/internal/payment-links?#{URI.encode_www_form(query.transform_keys(&:to_s))}")
  end

  def create_payment_link(merchant_code:, **attrs)
    post("/internal/payment-links", attrs.merge(merchant_code: merchant_code))
  end

  def update_payment_link_layout(public_id, merchant_code:, layout:)
    patch("/internal/payment-links/#{public_id}/checkout-layout",
          { merchant_code: merchant_code, layout: layout })
  end

  # ── Merchant KYB approval (ops — UBO threshold enforced in Core) ─────────

  # POST /internal/merchants/:code/kyb-approve
  def approve_merchant_kyb(merchant_code, approved_by:)
    post("/internal/merchants/#{merchant_code}/kyb-approve",
         { approved_by: approved_by })
  end

  # POST /internal/merchants/:code/enable-sandbox
  def update_sandbox_mode(merchant_code, granted_by:)
    post("/internal/merchants/#{merchant_code}/enable-sandbox",
         { granted_by: granted_by })
  end

  # POST /internal/merchants/:code/suspend
  def suspend_merchant(merchant_code, suspended_by:, reason: nil)
    post("/internal/merchants/#{merchant_code}/suspend",
         { suspended_by: suspended_by, reason: reason }.compact)
  end

  # POST /internal/merchants/:code/reactivate
  def reactivate_merchant(merchant_code, reactivated_by:)
    post("/internal/merchants/#{merchant_code}/reactivate",
         { reactivated_by: reactivated_by })
  end

  # ── KYB merchant self-service (merchant-facing verify flow) ──────────────────

  # GET /internal/merchants/:code/kyb-status
  def get_kyb_status(merchant_code)
    get("/internal/merchants/#{merchant_code}/kyb-status")
  end

  # PATCH /internal/merchants/:code/kyb-profile
  def update_kyb_profile(merchant_code, attrs)
    patch("/internal/merchants/#{merchant_code}/kyb-profile", attrs)
  end

  # PUT /internal/merchants/:code/contacts
  def update_merchant_contact(merchant_code, attrs)
    put("/internal/merchants/#{merchant_code}/contacts", attrs)
  end

  # PUT /internal/merchants/:code/addresses/:address_type
  def update_merchant_address(merchant_code, address_type, attrs)
    put("/internal/merchants/#{merchant_code}/addresses/#{address_type}", attrs)
  end

  # POST /internal/merchants/:code/documents (merchant KYB doc upload — legacy single-call path)
  def create_kyb_document(merchant_code, attrs)
    post("/internal/merchants/#{merchant_code}/documents", attrs)
  end

  # POST /internal/merchants/:code/documents/upload-intent (P21 presigned URL flow — step 1)
  def create_document_upload_intent(merchant_code, kind:, filename:, content_type:,
                                    size_bytes:, uploaded_by:, label: nil)
    post("/internal/merchants/#{merchant_code}/documents/upload-intent", {
      kind:         kind,
      filename:     filename,
      content_type: content_type,
      size_bytes:   size_bytes,
      uploaded_by:  uploaded_by,
      label:        label
    }.compact)
  end

  # PATCH /internal/documents/:id/confirm-upload (P21 presigned URL flow — step 3)
  def update_document_upload(document_id, checksum:)
    patch("/internal/documents/#{document_id}/confirm-upload", { checksum: checksum })
  end

  # DELETE /internal/documents/:id
  def delete_kyb_document(merchant_code, document_id)
    delete("/internal/merchants/#{merchant_code}/documents/#{document_id}", {})
  end

  # GET /internal/documents/:id/download-url
  def get_document_download_url(document_id)
    get("/internal/documents/#{document_id}/download-url")
  end

  # POST /internal/merchants/:code/service-agreements
  def create_service_agreement(merchant_code, attrs)
    post("/internal/merchants/#{merchant_code}/service-agreements", attrs)
  end

  # PUT /internal/merchants/:code/settlement-controls (merchant destination only)
  def update_settlement_destination(merchant_code, attrs)
    put("/internal/merchants/#{merchant_code}/settlement-controls", attrs)
  end

  # ── Payout destinations ────────────────────────────────────────────────────

  # GET /internal/merchants/:code/payout-destinations
  def list_payout_destinations(merchant_code)
    get("/internal/merchants/#{merchant_code}/payout-destinations")
  end

  # POST /internal/merchants/:code/payout-destinations
  def create_payout_destination(merchant_code, attrs)
    post("/internal/merchants/#{merchant_code}/payout-destinations", attrs)
  end

  # POST /internal/merchants/:code/payout-destinations/:id/set-default
  def update_default_payout_destination(merchant_code, destination_id)
    post("/internal/merchants/#{merchant_code}/payout-destinations/#{destination_id}/set-default", {})
  end

  # DELETE /internal/merchants/:code/payout-destinations/:id
  def deactivate_payout_destination(merchant_code, destination_id)
    delete("/internal/merchants/#{merchant_code}/payout-destinations/#{destination_id}", {})
  end

  # POST /internal/merchants/:code/payout-destinations/:id/verify
  def approve_payout_destination(merchant_code, destination_id, verified_by:)
    post("/internal/merchants/#{merchant_code}/payout-destinations/#{destination_id}/verify",
      { verified_by: verified_by })
  end

  # POST /internal/merchants/:code/payout-destinations/:id/reject
  def reject_payout_destination(merchant_code, destination_id)
    post("/internal/merchants/#{merchant_code}/payout-destinations/#{destination_id}/reject", {})
  end

  # ── Escrow Holds ─────────────────────────────────────────────────────────────

  # GET /internal/escrow/holds?merchant_code=&state=
  def list_escrow_holds(merchant_code:, state: nil)
    path = "/internal/escrow/holds?merchant_code=#{CGI.escape(merchant_code.to_s)}"
    path += "&state=#{CGI.escape(state.to_s)}" if state.present?
    get(path)
  end

  # GET /internal/escrow/holds/:id
  def get_escrow_hold(public_id)
    get("/internal/escrow/holds/#{public_id}")
  end

  # POST /internal/escrow/holds/:id/resolve-dispute
  def resolve_escrow_dispute(public_id, outcome:, note:)
    post("/internal/escrow/holds/#{public_id}/resolve-dispute", {
      outcome: outcome,
      actor: "ops",
      note: note
    })
  end

  # ── Split Rules ───────────────────────────────────────────────────────────────

  # GET /internal/split-rules?merchant_code=
  def list_split_rules(merchant_code:)
    get("/internal/split-rules?merchant_code=#{CGI.escape(merchant_code.to_s)}")
  end

  # POST /internal/split-rules
  def create_split_rule(merchant_code:, name:, legs:, **_opts)
    post("/internal/split-rules", { merchant_code: merchant_code, name: name, legs: legs })
  end

  # GET /internal/split-rules/:id
  def get_split_rule(public_id)
    get("/internal/split-rules/#{public_id}")
  end

  # POST /internal/split-rules/:id/deactivate
  def deactivate_split_rule(public_id)
    post("/internal/split-rules/#{public_id}/deactivate", {})
  end

  # ── Disputes (portal → core, service-token authenticated) ─────────────────

  # POST /internal/payments/:payment_id/disputes
  # Simulates a network-raised dispute against a test-mode payment.
  def create_dispute(payment_id, reason:, network: "simulator")
    post("/internal/payments/#{payment_id}/disputes", { reason: reason, network: network })
  end

  # POST /internal/disputes/:id/evidence
  def create_dispute_evidence(dispute_core_id)
    post("/internal/disputes/#{dispute_core_id}/evidence", {})
  end

  # POST /internal/disputes/:id/resolve
  def resolve_dispute(dispute_core_id, outcome)
    post("/internal/disputes/#{dispute_core_id}/resolve", { outcome: outcome })
  end

  # ── KYB / Compliance (ops read + write) ───────────────────────────────────

  # GET /internal/merchants/:code/beneficial-owners
  def list_beneficial_owners(merchant_code)
    get("/internal/merchants/#{merchant_code}/beneficial-owners")
  end

  # POST /internal/merchants/:code/beneficial-owners
  # subject_ref: UUID (caller generates; will point to PII vault when KMS is wired)
  # role: "director" | "ubo" | "both"
  # ownership_bps: integer 0-10000 (100 bps = 1%)
  def create_beneficial_owner(merchant_code, subject_ref:, role:, ownership_bps:,
                              subject_name: nil, subject_dob: nil)
    post("/internal/merchants/#{merchant_code}/beneficial-owners", {
      subject_ref: subject_ref,
      role: role,
      ownership_bps: ownership_bps,
      subject_name: subject_name,
      subject_dob: subject_dob
    }.compact)
  end

  # POST /internal/merchants/:code/kyb-start-review
  def create_kyb_review(merchant_code, reviewed_by:)
    post("/internal/merchants/#{merchant_code}/kyb-start-review",
         { reviewed_by: reviewed_by })
  end

  # POST /internal/merchants/:code/kyb-resubmit
  def resubmit_kyb(merchant_code, resubmitted_by:)
    post("/internal/merchants/#{merchant_code}/kyb-resubmit",
         { resubmitted_by: resubmitted_by })
  end

  # GET /internal/merchants/:code/documents
  def list_kyb_documents(merchant_code)
    get("/internal/merchants/#{merchant_code}/documents")
  end

  # GET /internal/merchants/:code/screening-status
  def get_merchant_screening_status(merchant_code)
    get("/internal/merchants/#{merchant_code}/screening-status")
  end

  # PATCH /internal/merchants/:code/documents/:doc_id/review
  def update_kyb_document(merchant_code, document_id, status:, reviewer_code:, reviewer_notes: nil)
    patch("/internal/merchants/#{merchant_code}/documents/#{document_id}/review",
          { status: status, reviewer_code: reviewer_code,
            reviewer_notes: reviewer_notes }.compact)
  end

  # ── Settlement dispatch approvals (SoD enforced in Core) ─────────────────

  # POST /internal/settlement-batches/:batch_id/approve-dispatch
  def approve_settlement_dispatch(batch_id, approved_by:)
    post("/internal/settlement-batches/#{batch_id}/approve-dispatch",
         { approved_by: approved_by })
  end

  # POST /internal/settlement-batches/:batch_id/reject-dispatch
  def reject_settlement_dispatch(batch_id, rejected_by:, reason: nil)
    post("/internal/settlement-batches/#{batch_id}/reject-dispatch",
         { rejected_by: rejected_by, reason: reason }.compact)
  end

  # GET /internal/merchants/:merchant_id/settlement-controls
  def get_settlement_controls(merchant_id)
    get("/internal/merchants/#{merchant_id}/settlement-controls")
  end

  # PUT /internal/merchants/:merchant_id/settlement-controls
  def update_settlement_controls(merchant_id, approval_threshold:, approver_user_codes:,
                                 settlement_frequency: nil, settlement_day: nil,
                                 settlement_delay_days: nil, minimum_payout_pesewas: nil,
                                 reserve_rate_bps: nil, reserve_release_days: nil,
                                 on_hold: nil, hold_reason: nil)
    put("/internal/merchants/#{merchant_id}/settlement-controls",
        {
          approval_threshold:     approval_threshold,
          approver_user_codes:    approver_user_codes,
          settlement_frequency:   settlement_frequency,
          settlement_day:         settlement_day,
          settlement_delay_days:  settlement_delay_days,
          minimum_payout_pesewas: minimum_payout_pesewas,
          reserve_rate_bps:       reserve_rate_bps,
          reserve_release_days:   reserve_release_days,
          on_hold:                on_hold,
          hold_reason:            hold_reason
        }.compact)
  end

  # ── Checkout config ───────────────────────────────────────────────────────

  # GET /internal/merchants/:merchant_code/checkout-config
  def get_checkout_config(merchant_code)
    get("/internal/merchants/#{merchant_code}/checkout-config")
  end

  # PATCH /internal/merchants/:merchant_code/checkout-config
  # Accepts any subset of: allowed_methods, brand_colour, display_name, default_locale,
  # support_email, support_phone, website_url, terms_url, privacy_url, refund_policy_url
  # Pass nil values to explicitly clear a field (e.g. logo_url: nil removes the logo).
  def update_checkout_config(merchant_code, **attrs)
    patch("/internal/merchants/#{merchant_code}/checkout-config", attrs)
  end

  # PATCH /internal/merchants/:merchant_code/checkout-config (refund policy fields)
  def update_refund_policy(merchant_code, refund_window_days: nil, partial_refunds_enabled: nil,
                           requires_approval_above_pesewas: nil)
    patch("/internal/merchants/#{merchant_code}/checkout-config",
          {
            refund_window_days:              refund_window_days,
            partial_refunds_enabled:         partial_refunds_enabled,
            requires_approval_above_pesewas: requires_approval_above_pesewas
          }.compact)
  end

  # PATCH /internal/merchants/:merchant_code/checkout-config/logo
  def update_checkout_logo(merchant_code, logo_url:)
    patch("/internal/merchants/#{merchant_code}/checkout-config/logo",
          { logo_url: logo_url })
  end

  # ── Checkout template ─────────────────────────────────────────────────────

  # GET /internal/merchants/:merchant_code/checkout-template?mode=live
  def get_checkout_template(merchant_code, mode: "live")
    get("/internal/merchants/#{merchant_code}/checkout-template", { mode: mode })
  end

  # PATCH /internal/merchants/:merchant_code/checkout-template
  # Accepts: mode, font_family, brand_color, methods
  # Always auto-publishes after updating the draft.
  def update_checkout_template(merchant_code, **attrs)
    patch("/internal/merchants/#{merchant_code}/checkout-template", attrs.compact)
  end

  # GET /internal/merchants/:merchant_code/checkout-analytics
  def get_checkout_analytics(merchant_code, from: nil, to: nil)
    params = {}
    params[:from] = from if from
    params[:to]   = to   if to
    get("/internal/merchants/#{merchant_code}/checkout-analytics", params)
  end

  # ── Reconciliation (ops read-only) ────────────────────────────────────────

  # GET /internal/merchants/:merchant_id/reconciliation-breaks
  def list_reconciliation_breaks(merchant_code)
    get("/internal/merchants/#{merchant_code}/reconciliation-breaks")
  end

  # GET /internal/reconciliation-breaks (cross-merchant, ops only)
  def list_all_reconciliation_breaks(params = {})
    query = params.reject { |_, v| v.blank? }
    path  = query.any? ? "/internal/reconciliation-breaks?#{query.to_query}" : "/internal/reconciliation-breaks"
    get(path)
  end

  # GET /internal/reconciliation-breaks/:id
  def get_reconciliation_break(public_id)
    get("/internal/reconciliation-breaks/#{public_id}")
  end

  # POST /internal/reconciliation-breaks/:id/propose-adjustment
  def propose_reconciliation_adjustment(public_id, proposed_by:, amount:, direction:,
                                        resolution_code:, resolution_note: nil)
    post("/internal/reconciliation-breaks/#{public_id}/propose-adjustment", {
      proposed_by: proposed_by,
      amount: amount,
      direction: direction,
      resolution_code: resolution_code,
      resolution_note: resolution_note
    }.compact)
  end

  # POST /internal/settlement-reports/upload
  def upload_settlement_report(provider_code:, mode:, currency:, csv_content:)
    post("/internal/settlement-reports/upload", {
      provider_code: provider_code,
      mode:          mode,
      currency:      currency,
      csv_content:   csv_content
    })
  end

  # ── Bank Statements (ops import / reconciliation) ─────────────────────────

  # GET /internal/bank-statements
  def list_bank_statements(account_reference: nil)
    params = account_reference ? "?account_reference=#{URI.encode_www_form_component(account_reference)}" : ""
    get("/internal/bank-statements#{params}")
  end

  # GET /internal/bank-statements/:id
  def get_bank_statement(id)
    get("/internal/bank-statements/#{id}")
  end

  # POST /internal/bank-statements
  def create_bank_statement(attrs)
    post("/internal/bank-statements", attrs)
  end

  # ── Customers (P11) ───────────────────────────────────────────────────────

  # GET /internal/merchants/:code/customers
  def list_customers(merchant_code:, starting_after: nil)
    query = {}
    query = query.merge(starting_after: starting_after) if starting_after
    qs    = query.any? ? "?#{URI.encode_www_form(query.transform_keys(&:to_s))}" : ""
    get("/internal/merchants/#{merchant_code}/customers#{qs}")
  end

  # GET /internal/customers/:id
  def get_customer(public_id)
    get("/internal/customers/#{public_id}")
  end

  # GET /internal/customers/:id/behaviour
  def get_customer_behaviour(public_id)
    get("/internal/customers/#{public_id}/behaviour")
  end

  # ── Cross-domain activity feed ───────────────────────────────────────────

  # GET /internal/merchants/:code/activity
  def get_merchant_activity(merchant_code:, before: nil, limit: 50, domains: nil)
    query = { limit: limit }
    query[:before]  = before  if before
    query[:domains] = domains if domains
    qs = "?#{URI.encode_www_form(query.transform_keys(&:to_s))}"
    get("/internal/merchants/#{merchant_code}/activity#{qs}")
  end

  # ── Settlement batches (P9) ───────────────────────────────────────────────

  # GET /internal/merchants/:code/settlement-batches
  def list_settlement_batches(merchant_code:, starting_after: nil)
    query = {}
    query = query.merge(starting_after: starting_after) if starting_after
    qs    = query.any? ? "?#{URI.encode_www_form(query.transform_keys(&:to_s))}" : ""
    get("/internal/merchants/#{merchant_code}/settlement-batches#{qs}")
  end

  # GET /internal/settlement-batches-info/:id
  def get_settlement_batch(id)
    get("/internal/settlement-batches-info/#{id}")
  end

  # GET /internal/merchants/:code/dashboard/settlement
  def get_merchant_settlement_dashboard(merchant_code)
    get("/internal/merchants/#{merchant_code}/dashboard/settlement")
  end

  # GET /internal/dashboard/ops
  def get_ops_settlement_dashboard
    get("/internal/dashboard/ops")
  end

  # ── Pricing ───────────────────────────────────────────────────────────────

  # GET /internal/pricing-plans
  def list_pricing_plans
    get("/internal/pricing-plans")
  end

  # POST /internal/pricing-plans
  def create_pricing_plan(attrs)
    post("/internal/pricing-plans", attrs)
  end

  # GET /internal/pricing-plans/:plan_id
  def get_pricing_plan(plan_id)
    get("/internal/pricing-plans/#{plan_id}")
  end

  # POST /internal/pricing-plans/:plan_id/rules
  def create_pricing_rule(plan_id, attrs)
    post("/internal/pricing-plans/#{plan_id}/rules", attrs)
  end

  # POST /internal/pricing-plans/:plan_id/activate
  def activate_pricing_plan(plan_id)
    post("/internal/pricing-plans/#{plan_id}/activate", {})
  end

  # POST /internal/pricing-plans/:id/request-default  (maker-checker step 1)
  def request_default_plan(plan_id, requested_by)
    post("/internal/pricing-plans/#{plan_id}/request-default", { requested_by: requested_by })
  end

  # GET /internal/pricing-plans/default-requests
  def list_default_requests
    get("/internal/pricing-plans/default-requests")
  end

  # GET /internal/pricing-plans/default-requests/:id
  def get_default_request(request_id)
    get("/internal/pricing-plans/default-requests/#{request_id}")
  end

  # POST /internal/pricing-plans/default-requests/:id/approve  (maker-checker step 2)
  # scheduled_at: ISO8601 datetime string — nil means apply immediately
  def approve_default_request(request_id, approved_by, scheduled_at: nil)
    body = { approved_by: approved_by }
    body = body.merge(scheduled_at: scheduled_at) if scheduled_at
    post("/internal/pricing-plans/default-requests/#{request_id}/approve", body)
  end

  # POST /internal/pricing-plans/default-requests/:id/reject
  def reject_default_request(request_id, rejected_by, reason: nil)
    post("/internal/pricing-plans/default-requests/#{request_id}/reject",
         { rejected_by: rejected_by, reason: reason }.compact)
  end

  # GET /internal/pricing-plans/scheduled-default
  def get_scheduled_default_change
    get("/internal/pricing-plans/scheduled-default")
  end

  # GET /internal/merchants/:code/pricing-plan
  def get_merchant_pricing_plan(merchant_code)
    get("/internal/merchants/#{merchant_code}/pricing-plan")
  end

  # PATCH /internal/merchants/:code/pricing-plan
  def assign_merchant_pricing_plan(merchant_code, plan_id)
    patch("/internal/merchants/#{merchant_code}/pricing-plan", { plan_id: plan_id })
  end

  # GET /internal/merchants/:code/fee-invoices
  def list_fee_invoices(merchant_code:, limit: nil, offset: nil)
    query = {}
    query = query.merge("limit" => limit)   if limit
    query = query.merge("offset" => offset) if offset
    qs    = query.any? ? "?#{URI.encode_www_form(query)}" : ""
    get("/internal/merchants/#{merchant_code}/fee-invoices#{qs}")
  end



  # ── Reserves ─────────────────────────────────────────────────────────────

  # GET /internal/merchants/:merchant_code/reserves/forecast
  def get_reserve_forecast(merchant_code)
    get("/internal/merchants/#{merchant_code}/reserves/forecast")
  end

  # GET /internal/merchants/:merchant_code/reserves (export — no pagination cap)
  def export_reserve_holds(merchant_code, q: nil, from: nil, to: nil)
    qs = { export: true }
    qs[:q]    = q    if q.present?
    qs[:from] = from if from.present?
    qs[:to]   = to   if to.present?
    get("/internal/merchants/#{merchant_code}/reserves?#{qs.to_query}")
  end

  # GET /internal/merchants/:merchant_code/reserves
  def get_reserves(merchant_code, limit: 50, offset: 0, state: nil, q: nil, from: nil, to: nil)
    qs = { limit: limit, offset: offset }
    qs[:state] = state if state.present?
    qs[:q]     = q     if q.present?
    qs[:from]  = from  if from.present?
    qs[:to]    = to    if to.present?
    get("/internal/merchants/#{merchant_code}/reserves?#{qs.to_query}")
  end

  # Alias for merchant show page (returns policy + summary + holds)
  def list_merchant_reserves(merchant_code, params = {})
    qs = params.any? ? "?#{params.to_query}" : ""
    get("/internal/merchants/#{merchant_code}/reserves#{qs}")
  end

  # POST /internal/merchants/:merchant_code/reserves
  def create_reserve_policy(merchant_code, params)
    post("/internal/merchants/#{merchant_code}/reserves", params)
  end

  # POST /internal/reserves/:id/approve
  def approve_reserve_policy(policy_id, approved_by:)
    post("/internal/reserves/#{policy_id}/approve", { approved_by: approved_by })
  end

  # POST /internal/reserves/:id/deactivate
  def deactivate_reserve_policy(policy_id)
    post("/internal/reserves/#{policy_id}/deactivate", {})
  end

  # POST /internal/reserves/:id/acknowledge
  def acknowledge_reserve_policy(policy_id, acknowledged_by:)
    post("/internal/reserves/#{policy_id}/acknowledge", { acknowledged_by: acknowledged_by })
  end

  # ── FX rates ──────────────────────────────────────────────────────────────

  # GET /internal/fx-rates
  def list_fx_rates
    get("/internal/fx-rates")
  end

  # ── Adjustment approvals (ops — SoD enforced in Core) ─────────────────────

  # POST /internal/adjustment_approvals/:break_id/approve
  def approve_adjustment(break_id:, approved_by:)
    post("/internal/adjustment_approvals/#{break_id}/approve", { approved_by: approved_by })
  end

  # POST /internal/adjustment_approvals/:break_id/reject
  def reject_adjustment(break_id:, rejected_by:, rejected_reason:)
    post("/internal/adjustment_approvals/#{break_id}/reject",
         { rejected_by: rejected_by, rejected_reason: rejected_reason })
  end

  # GET /internal/merchants/:merchant_code/receipt-settings
  def get_receipt_settings(merchant_code)
    get("/internal/merchants/#{merchant_code}/receipt-settings")
  end

  # PATCH /internal/merchants/:merchant_code/receipt-settings
  def update_receipt_settings(merchant_code, settings)
    patch("/internal/merchants/#{merchant_code}/receipt-settings", { settings: settings })
  end

  def openapi_spec
    resp = @conn.get("/api/openapi")
    resp.success? ? JSON.parse(resp.body) : {}
  rescue StandardError
    {}
  end

  # GET /internal/risk/flagged-payments
  def list_flagged_payments(decision:, limit: 25, after: nil)
    get("/internal/risk/flagged-payments", { decision: decision, limit: limit, after: after }.compact)
  end

  # GET /internal/risk/flagged-payments/:id
  def get_flagged_payment(id)
    get("/internal/risk/flagged-payments/#{id}")
  end

  # GET /internal/webhook-events
  def list_incoming_webhooks(provider_code: nil, event_type: nil, state: nil, mode: nil, after: nil, limit: 50)
    get("/internal/webhook-events",
        { provider_code: provider_code, event_type: event_type, state: state,
          mode: mode, after: after, limit: limit }.compact)
  end

  # GET /internal/webhook-events/:id
  def get_incoming_webhook(id)
    get("/internal/webhook-events/#{id}")
  end

  # POST /internal/risk/flagged-payments/:id/dispose
  def dispose_flagged_payment(id, label:, dispositioned_by:, note: nil)
    post("/internal/risk/flagged-payments/#{id}/dispose",
         { label: label, dispositioned_by: dispositioned_by, note: note }.compact)
  end

  private

  NETWORK_ERRORS = [
    Faraday::TimeoutError,
    Faraday::ConnectionFailed,
    Faraday::RetriableResponse
  ].freeze

  def post(path, body)
    response = @conn.post(path, body, request_headers)
    handle(response)
  rescue *NETWORK_ERRORS => e
    Result.new(success?: false, error_code: "network_error", error_message: e.message)
  end

  def get(path, params = nil)
    response = @conn.get(path, params, request_headers)
    handle(response)
  rescue *NETWORK_ERRORS => e
    Result.new(success?: false, error_code: "network_error", error_message: e.message)
  end

  def delete(path, body)
    response = @conn.delete(path, body, request_headers)
    handle(response)
  rescue *NETWORK_ERRORS => e
    Result.new(success?: false, error_code: "network_error", error_message: e.message)
  end

  def patch(path, body)
    response = @conn.patch(path, body, request_headers)
    handle(response)
  rescue *NETWORK_ERRORS => e
    Result.new(success?: false, error_code: "network_error", error_message: e.message)
  end

  def put(path, body)
    response = @conn.put(path, body, request_headers)
    handle(response)
  rescue *NETWORK_ERRORS => e
    Result.new(success?: false, error_code: "network_error", error_message: e.message)
  end

  def handle(response)
    if response.success?
      Result.new(success?: true, body: response.body)
    else
      body  = response.body
      error = body.is_a?(Hash) ? (body.dig("error") || {}) : {}
      message = error["message"] || "Core API error (#{response.status})"
      if error["param"].present?
        detail = Array(error.dig("details", error["param"])).first
        message = detail.present? ? "#{error['param']}: #{detail}" : "#{message} (#{error['param']})"
      end
      Result.new(
        success?:      false,
        body:          body,
        error_code:    error["code"]    || response.status.to_s,
        error_message: message
      )
    end
  end

  def request_headers
    headers = {
      "X-Service-Name"  => "portal",
      "X-Service-Token" => service_secret,
      "X-Request-ID"    => CorrelationId.current
    }
    actor = Current.user&.user_code
    headers["X-Actor-Code"]    = actor if actor.present?
    headers["X-Merchant-Code"] = Current.user&.merchant_code if Current.user&.merchant_code.present?
    headers["X-Portal-Mode"]   = Current.mode if Current.mode.present?
    OpenTelemetry.propagation.inject(headers)
    if headers["traceparent"].blank? && CorrelationId.current.to_s.match?(/\A[0-9a-f]{32}\z/i)
      span_ctx = OpenTelemetry::Trace.current_span.context
      span_hex = span_ctx.valid? ? span_ctx.hex_span_id : SecureRandom.hex(8)
      headers["traceparent"] = "00-#{CorrelationId.current}-#{span_hex}-01"
    end
    headers
  end

  def base_url
    ENV.fetch("CORE_API_URL", "http://localhost:4000")
  end

  def service_secret
    ENV.fetch("CORE_PORTAL_SERVICE_SECRET") do
      raise "CORE_PORTAL_SERVICE_SECRET is not set — portal cannot call Core"
    end
  end
end
