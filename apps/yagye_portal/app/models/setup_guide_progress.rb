# frozen_string_literal: true

# Computes test-mode setup guide step completion for a merchant from local portal DB.
# Instantiated once per request in ApplicationController, stored on @_setup_guide_progress.
# All queries run against the portal's read models (Karafka-synced from Core events).
class SetupGuideProgress
  attr_reader :merchant_code

  def initialize(merchant_code:, kyb_approved: false)
    @merchant_code = merchant_code
    @kyb_approved  = kyb_approved
  end

  # ── Section 1: Set up your integration ─────────────────────────────────────

  def api_key_done?
    @api_key_done ||= PortalApiKey.active.for_mode("test").where(merchant_code: merchant_code).exists?
  end

  def webhook_done?
    @webhook_done ||= PortalWebhookEndpoint.kept.for_mode("test").where(merchant_code: merchant_code).exists?
  end

  # ── Section 2: Test everything works ───────────────────────────────────────

  def test_payment_done?
    @test_payment_done ||= Payment.for_merchant(merchant_code).for_portal_mode("test").exists?
  end

  def webhook_delivery_done?
    return false unless webhook_done?
    @webhook_delivery_done ||= begin
      PortalWebhookDelivery
        .where(merchant_code: merchant_code)
        .where(response_status: 200..299)
        .exists?
    end
  end

  # ── Section 3: Go live (locked) ────────────────────────────────────────────

  def kyb_done? = @kyb_approved

  # ── Progress summary ───────────────────────────────────────────────────────

  INTEGRATION_STEPS = %i[api_key_done? webhook_done?].freeze
  TEST_STEPS        = %i[test_payment_done? webhook_delivery_done?].freeze

  def integration_complete?
    INTEGRATION_STEPS.all? { |step| send(step) }
  end

  def test_complete?
    TEST_STEPS.all? { |step| send(step) }
  end

  def completed_count
    (INTEGRATION_STEPS + TEST_STEPS).count { |step| send(step) }
  end

  def total_steps = 4

  def all_done? = completed_count == total_steps

  # Returns the path of the first incomplete step so the guide can deep-link.
  def next_step_path(routes)
    return routes.developers_path           unless api_key_done?
    return routes.developers_webhooks_path  unless webhook_done?
    return routes.developers_path           unless test_payment_done?
    return routes.developers_webhooks_path  unless webhook_delivery_done?
    nil
  end
end
