# frozen_string_literal: true

require "test_helper"
require "support/integration_helpers"

class WelcomeOnboardingTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include IntegrationHelpers
  include WebMock::API

  setup do
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  # ── Merchant Welcome Flow (/signup → /welcome → /welcome/confirm) ──────────

  test "merchant signup redirects to welcome page with masked secret key, fixed KYB link, and dynamic country showcase" do
    secret_with_underscore = "ysk_test_OQot8eV_GyQyeJgDhox2v4DhknDyxeMzWHktyQsqg4P4"
    publishable            = "ypk_test_ok89FAOrWgLK22J"

    stub_request(:post, "#{CORE_API_URL}/internal/merchant-registrations")
      .to_return(
        status:  201,
        headers: { "Content-Type" => "application/json" },
        body:    {
          merchant_code:   "MCH-WELCOME-GH",
          merchant_name:   "Kora Retail Ghana",
          secret_key:      secret_with_underscore,
          publishable_key: publishable,
          mode:            "test"
        }.to_json
      )

    post merchant_registration_path, params: {
      business_name: "Kora Retail Ghana",
      country:       "GH",
      user: {
        first_name: "Bernard",
        last_name:  "Ansah",
        email:      "bernard@koraretail.gh",
        password:   "Password1!xx"
      }
    }

    assert_redirected_to welcome_path
    follow_redirect!
    assert_ok

    # Editorial header & credentials vault
    assert_match "Test Mode · Workspace Ready", response.body
    assert_match "Welcome, Bernard Ansah.", response.body
    assert_match publishable, response.body
    assert_match "Copy .env", response.body
    assert_match "Download .env", response.body

    # Secret key must be masked to `ysk_test_••••••••••••••••••••••••g4P4` in the visible display target
    assert_match "ysk_test_••••••••••••••••••••••••g4P4", response.body
    refute_match(/ysk_test_OQot8eV_GyQyeJgDhox2v4DhknDyxeMzWHktyQsqg4P4_•/, response.body)

    # Fixed KYB link target (/verify/profile instead of /)
    assert_match 'href="/verify/profile"', response.body

    # Dynamic right-hand showcase card reflects merchant country/currency & domain
    assert_match "Test Mode · GHS", response.body
    assert_match "Sandbox Payment Rails", response.body
    assert_match "Live Event Deliveries", response.body
    assert_match "api.koraretail.gh/webhooks", response.body

    # Confirming clears one-time session keys and redirects to dashboard
    stub_kyb_status("MCH-WELCOME-GH")
    post welcome_confirm_path
    assert_redirected_to authenticated_root_path

    # Refreshing /welcome after confirmation redirects straight to dashboard
    get welcome_path
    assert_redirected_to authenticated_root_path
  end

  test "merchant welcome right-hand showcase dynamically adapts currency and rails for Nigerian merchants" do
    stub_request(:post, "#{CORE_API_URL}/internal/merchant-registrations")
      .to_return(
        status:  201,
        headers: { "Content-Type" => "application/json" },
        body:    {
          merchant_code:   "MCH-WELCOME-NG",
          merchant_name:   "Lagos Commerce Ltd",
          secret_key:      "ysk_test_AbCdEfGhIjKlMnOpQrStUvWxYz1234567890abcdWXYZ",
          publishable_key: "ypk_test_ng1234567890",
          mode:            "test"
        }.to_json
      )

    post merchant_registration_path, params: {
      business_name: "Lagos Commerce Ltd",
      country:       "NG",
      user: {
        first_name: "Tunde",
        last_name:  "Bakare",
        email:      "tunde@lagoscommerce.ng",
        password:   "Password1!xx"
      }
    }

    follow_redirect!
    assert_ok
    assert_match "Test Mode · NGN", response.body
    assert_match "₦ 24,850", response.body
    assert_match "OPay / NIP", response.body
  end

  # ── Internal Staff Welcome Flow (TOTP enrollment → /welcome → console) ─────

  test "internal staff completing TOTP enrollment lands on Yagye Operations welcome with role, recovery codes, and dynamic ops showcase" do
    ops = create_internal_user_with_role("ops_manager")

    PortalMerchantApplication.create!(
      application_code: "APP-WELCOME-01",
      merchant_code:    "MCH-PENDING-01",
      legal_name:       "Accra Solar Systems Ltd",
      trading_name:     "Accra Solar",
      country:          "GH",
      status:           "submitted",
      last_event_id:    SecureRandom.uuid,
      last_applied_at:  Time.current
    )

    # Step 1: Sign in without TOTP → redirected to mandatory TOTP enrollment
    post user_session_path, params: {
      user: { email: ops.email, password: "Password1!xx" }
    }
    assert_redirected_to users_totp_enrollment_path

    # Fetch enrollment page to initialize pending_otp_secret in session
    get users_totp_enrollment_path
    assert_ok

    secret = session[:pending_otp_secret]
    assert secret.present?
    valid_code = ROTP::TOTP.new(secret, issuer: "Yagye").now

    # Step 2: Complete TOTP enrollment → redirected to /welcome for internal staff
    post users_complete_totp_enrollment_path, params: { otp_code: valid_code }
    assert_redirected_to welcome_path

    codes = session[:totp_just_enrolled_codes]
    assert_equal User::RECOVERY_CODE_COUNT, codes.length

    follow_redirect!
    assert_ok

    # Editorial staff welcome & vault
    assert_match "Yagye Operations · Staff Access Ready", response.body
    assert_match "Welcome, Ops Internal.", response.body
    assert_match "Staff access &amp; recovery codes", response.body
    assert_match "Ops Manager", response.body
    assert_match "15m idle timeout", response.body
    assert_match "Copy codes", response.body
    assert_match "Download .txt", response.body
    codes.each { |code| assert_match code, response.body }

    # Operations queues links
    assert_match 'href="/kyb-reviews"', response.body
    assert_match 'href="/settlement-batches"', response.body
    assert_match 'href="/developers/providers"', response.body

    # Dynamic right-hand Operations showcase includes real pending KYB application
    assert_match "Live Rail Throughput", response.body
    assert_match "Dual-Control Approvals", response.body
    assert_match "Accra Solar", response.body

    # Confirming clears recovery codes from session and opens Operations Console
    post welcome_confirm_path
    assert_redirected_to authenticated_root_path

    get welcome_path
    assert_redirected_to authenticated_root_path
  end

  test "invited compliance staff enabling TOTP via settings also receives the tailored Compliance Staff Welcome view" do
    compliance = create_internal_user_with_role("compliance_manager")
    sign_in compliance

    get settings_totp_new_path
    assert_ok
    secret = session[:pending_otp_secret]
    valid_code = ROTP::TOTP.new(secret, issuer: "Yagye").now

    post settings_totp_path, params: { otp_code: valid_code }
    assert_redirected_to settings_totp_recovery_codes_path

    follow_redirect!
    assert_ok
    assert_match "Yagye Operations · Staff Access Ready", response.body
    assert_match "Compliance Manager", response.body
    assert_match "Compliance &amp; KYB Queue", response.body

    post settings_totp_acknowledge_path
    assert_redirected_to root_path
  end
end
