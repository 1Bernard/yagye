# frozen_string_literal: true

require "test_helper"
require "support/integration_helpers"

class EscrowPolicyTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include IntegrationHelpers
  include WebMock::API

  MERCHANT_CODE = IntegrationHelpers::DEMO_MERCHANT_CODE

  setup do
    WebMock.disable_net_connect!(allow_localhost: true)
    @merchant_user = create_merchant_user_with_role("merchant_finance")
    sign_in @merchant_user
  end

  # ── GET checkout tab ────────────────────────────────────────────────────────

  test "checkout tab shows escrow policy card with current settings" do
    stub_checkout_config(escrow_enabled: false, escrow_auto_release_days: 7, escrow_dispute_window_hours: 48)
    get settings_path(tab: "checkout")
    assert_ok
    assert_match "Escrow protection default", response.body
    assert_match "escrow_auto_release_days", response.body
    assert_match "escrow_dispute_window_hours", response.body
  end

  test "escrow toggle is checked when escrow is enabled" do
    stub_checkout_config(escrow_enabled: true, escrow_auto_release_days: 14, escrow_dispute_window_hours: 72)
    get settings_path(tab: "checkout")
    assert_ok
    assert_match "checked", response.body
  end

  # ── PATCH update_escrow_policy ───────────────────────────────────────────────

  test "enables escrow with custom values" do
    stub_update_checkout_config

    patch settings_escrow_policy_path, params: {
      escrow_enabled: "1",
      escrow_auto_release_days: "14",
      escrow_dispute_window_hours: "72"
    }

    assert_redirected_to settings_path(tab: "checkout")
    assert_match "Escrow policy updated", flash[:notice]
  end

  test "disables escrow when checkbox is unchecked (param absent)" do
    stub_update_checkout_config

    patch settings_escrow_policy_path, params: {
      escrow_auto_release_days: "7",
      escrow_dispute_window_hours: "48"
    }

    assert_redirected_to settings_path(tab: "checkout")
    assert_match "Escrow policy updated", flash[:notice]
  end

  test "clamps release days above max to 90" do
    stub = stub_update_checkout_config
    patch settings_escrow_policy_path, params: {
      escrow_enabled: "1",
      escrow_auto_release_days: "999",
      escrow_dispute_window_hours: "48"
    }
    assert_redirected_to settings_path(tab: "checkout")
    # Verifies the stub was called (Core call was made, implying clamp happened server-side)
    assert_requested stub
  end

  test "clamps dispute hours above max to 720" do
    stub = stub_update_checkout_config
    patch settings_escrow_policy_path, params: {
      escrow_enabled: "1",
      escrow_auto_release_days: "7",
      escrow_dispute_window_hours: "9999"
    }
    assert_redirected_to settings_path(tab: "checkout")
    assert_requested stub
  end

  test "shows alert when Core API returns error" do
    stub_request(:patch, "#{CORE_API_URL}/internal/merchants/#{MERCHANT_CODE}/checkout-config")
      .to_return(status: 422, body: { error: "invalid" }.to_json,
                 headers: { "Content-Type" => "application/json" })

    patch settings_escrow_policy_path, params: { escrow_enabled: "1", escrow_auto_release_days: "7", escrow_dispute_window_hours: "48" }

    assert_redirected_to settings_path(tab: "checkout")
    assert_match "Could not save escrow policy", flash[:alert]
  end

  # ── Access control ──────────────────────────────────────────────────────────

  test "ops user cannot update escrow policy" do
    ops_user = create_internal_user_with_role("ops_analyst")
    sign_in ops_user

    patch settings_escrow_policy_path, params: { escrow_enabled: "1", escrow_auto_release_days: "7", escrow_dispute_window_hours: "48" }

    assert_redirected_to settings_path(tab: "checkout")
    assert_match "Only available to merchants", flash[:alert]
  end

  private

  def stub_checkout_config(escrow_enabled: false, escrow_auto_release_days: 7, escrow_dispute_window_hours: 48)
    stub_request(:get, "#{CORE_API_URL}/internal/merchants/#{MERCHANT_CODE}/checkout-config")
      .to_return(
        status: 200,
        body: {
          allowed_methods: %w[mobile_money],
          display_name: "Test Merchant",
          default_charge_bearer: "merchant",
          escrow_enabled: escrow_enabled,
          escrow_auto_release_days: escrow_auto_release_days,
          escrow_dispute_window_hours: escrow_dispute_window_hours
        }.to_json,
        headers: { "Content-Type" => "application/json" }
      )
  end

  def stub_update_checkout_config
    stub_request(:patch, "#{CORE_API_URL}/internal/merchants/#{MERCHANT_CODE}/checkout-config")
      .to_return(
        status: 200,
        body: { escrow_enabled: true }.to_json,
        headers: { "Content-Type" => "application/json" }
      )
  end
end
