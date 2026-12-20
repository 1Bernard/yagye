# frozen_string_literal: true

module Acl
  # Translates a raw Core payment event payload into Portal's model language.
  #
  # This is the Anti-Corruption Layer (ACL) between Core's domain and Portal's.
  # All field name differences between Core and Portal are resolved here — nowhere else.
  #
  # Core field  → Portal column   Reason for difference
  # ----------    -------------   ---------------------
  # state       → status          Core: state-machine term. Portal: UI-facing term.
  # method      → payment_method  Portal disambiguates from Ruby's Object#method.
  class CorePaymentEvent
    def initialize(payload)
      @p = payload
    end

    def valid? = @p["public_id"].present?

    # ── Identity ──────────────────────────────────────────────────────────────

    def public_id     = @p["public_id"]
    def merchant_code = @p["merchant_code"]
    def event_type    = @p["event_type"]

    # ── Translations (Core name ≠ Portal column name) ─────────────────────────

    # Core state-machine names → Portal UI-facing status labels.
    # "succeeded" → "paid" is the canonical example: Core records the fact of
    # authorisation, Portal shows the customer-facing outcome.
    STATE_MAP = {
      "created"          => "created",
      "processing"       => "processing",
      "requires_action"  => "requires_action",
      "authorised"       => "processing",
      "succeeded"        => "paid",
      "failed"           => "failed",
      "cancelled"        => "cancelled",
      "indeterminate"    => "indeterminate",
      "disputed"           => "disputed",
      "refunded"           => "refunded",
      "partially_refunded" => "partially_refunded",
      "chargebacked"       => "chargebacked",
      # Escrow lifecycle states
      "escrow_held"      => "escrow_held",
      "escrow_disputed"  => "escrow_disputed",
      "escrow_released"  => "escrow_released",
      "escrow_refunded"  => "refunded"
    }.freeze

    def status         = STATE_MAP.fetch(@p["state"].to_s, @p["state"].to_s)
    def payment_method = @p["method"]

    # ── Direct mappings ───────────────────────────────────────────────────────

    def amount          = @p["amount"].to_i
    def currency        = @p["currency"].presence || "GHS"
    def reference       = @p["merchant_reference"]
    def description     = @p["description"]
    # Core uses "sandbox" + "simulation" for non-live payments;
    # Portal normalises both to "test" to match Current.mode.
    def mode
      case @p["mode"]
      when "sandbox", "simulation" then "test"
      when "live"                  then "live"
      else @p["mode"].to_s
      end
    end
    def provider        = @p["provider"].presence || @p["provider_code"].presence
    def customer_msisdn = @p["customer_msisdn"]
    def customer_email  = @p["customer_email"]
    def metadata        = @p["metadata"] || {}
    def paid_at                = @p["paid_at"]
    def settled_at             = @p["settled_at"]

    # ── Fee & Refund breakdown ────────────────────────────────────────────────
    # net_amount = amount - platform_fee. When nil the event predates fee recording.
    # fee_kind: "psp_margin" (Yagye is the PSP, platform credentials) or
    #           "orchestration_fee" (merchant's own PSP credentials, Yagye routes only).
    def hold_public_id    = @p["hold_public_id"]
    def net_amount        = @p.key?("net_amount") ? @p["net_amount"].to_i : nil
    def fee_amount        = net_amount.nil? ? nil : (amount - net_amount)
    def fee_kind          = @p["fee_kind"].presence || "psp_margin"
    def credential_source = @p["credential_source"].presence || "platform"
    def refund_amount     = @p.key?("refund_amount") ? @p["refund_amount"].to_i : nil
    def refund_fee_credit = @p.key?("refund_fee_credit") ? @p["refund_fee_credit"].to_i : 0
    def refunded_amount   = @p.key?("refunded_amount") ? @p["refunded_amount"].to_i : nil
    def event_id        = @p["event_id"].to_s

    # ── Fulfilment / shipping risk signals ────────────────────────────────────
    # These three come from the merchant at payment creation time.
    # billing_shipping_match is a boolean computed by the merchant — never an address.
    def fulfilment_type        = @p["fulfilment_type"].presence
    def shipping_country       = @p["shipping_country"].presence
    def billing_shipping_match = @p.key?("billing_shipping_match") ? @p["billing_shipping_match"] : nil

    # ── ML risk signals ───────────────────────────────────────────────────────
    # Present on payment.risk_flagged events; may also appear on payment.succeeded
    # when the scoring service returns a decision alongside the payment state.
    def risk_decision  = @p["risk_decision"].presence
    def risk_score     = @p.key?("risk_score") && !@p["risk_score"].nil? ? @p["risk_score"].to_f : nil
    def risk_flagged_at = @p["risk_flagged_at"]
  end
end
