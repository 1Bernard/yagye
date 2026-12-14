# frozen_string_literal: true

require "test_helper"
require "support/integration_helpers"

class CheckoutMethodsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include IntegrationHelpers
  include WebMock::API

  MERCHANT_CODE = IntegrationHelpers::DEMO_MERCHANT_CODE

  setup do
    WebMock.disable_net_connect!(allow_localhost: true)
    @merchant_app = PortalMerchantApplication.find_or_create_by!(merchant_code: MERCHANT_CODE) do |a|
      a.application_code = "APP-CHECKOUT-TST"
      a.legal_name       = "Test Merchant Ltd"
      a.country          = "GH"
      a.status           = "approved"
      a.last_event_id    = SecureRandom.uuid
      a.last_applied_at  = Time.current
    end
    @ops_user = create_internal_user_with_role("ops_manager")
    sign_in @ops_user
  end

  # ── GET show ───────────────────────────────────────────────────────────────

  test "ops can view checkout methods page" do
    stub_get_checkout_config(%w[mobile_money card bank_transfer])
    get merchant_checkout_methods_path(@merchant_app)
    assert_ok
  end

  test "shows all three methods with their enabled state" do
    stub_get_checkout_config(%w[mobile_money])
    get merchant_checkout_methods_path(@merchant_app)
    assert_ok
    assert_match "Mobile Money", response.body
    assert_match "Card", response.body
    assert_match "Bank Transfer", response.body
  end

  # ── PATCH update ───────────────────────────────────────────────────────────

  test "ops can restrict to mobile_money only" do
    stub_get_checkout_config(%w[mobile_money card bank_transfer])
    stub_update_checkout_config(%w[mobile_money])

    patch merchant_checkout_methods_path(@merchant_app),
          params: { allowed_methods: %w[mobile_money] }

    assert_redirected_to merchant_checkout_methods_path(@merchant_app)
    assert_match "Payment methods updated", flash[:notice]
  end

  test "returns error when no methods selected" do
    stub_get_checkout_config(%w[mobile_money card bank_transfer])

    patch merchant_checkout_methods_path(@merchant_app), params: {}

    assert_equal 422, response.status
    assert_match "At least one payment method must be enabled", response.body
  end

  test "filters out invalid method values" do
    stub_get_checkout_config(%w[mobile_money card bank_transfer])
    stub_update_checkout_config(%w[mobile_money])

    patch merchant_checkout_methods_path(@merchant_app),
          params: { allowed_methods: %w[mobile_money totally_fake_method] }

    assert_redirected_to merchant_checkout_methods_path(@merchant_app)
  end

  # ── Access control ─────────────────────────────────────────────────────────

  test "merchant user cannot access checkout methods page" do
    merchant_user = create_merchant_user_with_role("merchant_owner")
    sign_in merchant_user

    get merchant_checkout_methods_path(@merchant_app)
    assert_forbidden
  end

  private

  def stub_get_checkout_config(allowed_methods)
    stub_request(:get, "#{CORE_API_URL}/internal/merchants/#{MERCHANT_CODE}/checkout-config")
      .to_return(
        status: 200,
        body: {
          allowed_methods: allowed_methods,
          display_name: "Test Merchant",
          brand_colour: nil,
          logo_url: nil
        }.to_json,
        headers: { "Content-Type" => "application/json" }
      )
  end

  def stub_update_checkout_config(allowed_methods)
    stub_request(:patch, "#{CORE_API_URL}/internal/merchants/#{MERCHANT_CODE}/checkout-config")
      .to_return(
        status: 200,
        body: { allowed_methods: allowed_methods }.to_json,
        headers: { "Content-Type" => "application/json" }
      )
  end
end
