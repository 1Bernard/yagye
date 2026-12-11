# frozen_string_literal: true

require "test_helper"
require "support/integration_helpers"

class PayoutRecipientsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include IntegrationHelpers
  include WebMock::API

  MERCHANT_CODE = IntegrationHelpers::DEMO_MERCHANT_CODE

  def setup
    WebMock.disable_net_connect!(allow_localhost: true)
    @owner     = create_merchant_user_with_role("merchant_owner")
    @finance   = create_merchant_user_with_role("merchant_finance")
    @developer = create_merchant_user_with_role("merchant_developer")
  end

  # ── Index ───────────────────────────────────────────────────────────────────

  test "merchant_owner can view payout recipients" do
    stub_list([])
    sign_in @owner
    get "/payout-recipients"
    assert_response :success
  end

  test "merchant_finance can view payout recipients" do
    stub_list([])
    sign_in @finance
    get "/payout-recipients"
    assert_response :success
  end

  test "merchant_developer cannot view payout recipients" do
    sign_in @developer
    get "/payout-recipients"
    assert_redirected_to root_path
  end

  # ── Create ──────────────────────────────────────────────────────────────────

  test "merchant_owner can create a recipient" do
    stub_create(id: "prc_abc", recipient_name: "Driver", kind: "mobile_money", active: true)
    sign_in @owner
    post "/payout-recipients", params: {
      kind: "mobile_money", recipient_name: "Driver",
      msisdn: "0241234567", network: "mtn"
    }
    assert_redirected_to "/payout-recipients"
  end

  test "merchant_developer cannot create a recipient" do
    sign_in @developer
    post "/payout-recipients", params: { kind: "mobile_money", recipient_name: "X" }
    assert_redirected_to root_path
  end

  # ── Update ──────────────────────────────────────────────────────────────────

  test "merchant_owner can update a recipient" do
    stub_update("prc_abc", recipient_name: "New Name")
    sign_in @owner
    patch "/payout-recipients/prc_abc", params: { recipient_name: "New Name" }
    assert_redirected_to "/payout-recipients"
  end

  test "merchant_developer cannot update a recipient" do
    sign_in @developer
    patch "/payout-recipients/prc_abc", params: { recipient_name: "X" }
    assert_redirected_to root_path
  end

  # ── Disable ─────────────────────────────────────────────────────────────────

  test "merchant_owner can disable a recipient" do
    stub_disable("prc_abc")
    sign_in @owner
    post "/payout-recipients/prc_abc/disable"
    assert_redirected_to "/payout-recipients"
  end

  test "merchant_developer cannot disable a recipient" do
    sign_in @developer
    post "/payout-recipients/prc_abc/disable"
    assert_redirected_to root_path
  end

  # ── Enable ──────────────────────────────────────────────────────────────────

  test "merchant_owner can enable a recipient" do
    stub_enable("prc_abc")
    sign_in @owner
    post "/payout-recipients/prc_abc/enable"
    assert_redirected_to "/payout-recipients"
  end

  private

  def stub_list(recipients)
    stub_request(:get, %r{localhost:4000/internal/merchants/#{MERCHANT_CODE}/payout-recipients$})
      .to_return(status: 200,
                 body: { object: "list", data: recipients }.to_json,
                 headers: { "Content-Type" => "application/json" })
  end

  def stub_create(attrs)
    stub_request(:post, %r{localhost:4000/internal/merchants/#{MERCHANT_CODE}/payout-recipients$})
      .to_return(status: 201, body: attrs.to_json,
                 headers: { "Content-Type" => "application/json" })
  end

  def stub_update(id, attrs)
    stub_request(:patch, %r{localhost:4000/internal/merchants/#{MERCHANT_CODE}/payout-recipients/#{id}$})
      .to_return(status: 200, body: attrs.to_json,
                 headers: { "Content-Type" => "application/json" })
  end

  def stub_disable(id)
    stub_request(:post, %r{localhost:4000/internal/merchants/#{MERCHANT_CODE}/payout-recipients/#{id}/disable$})
      .to_return(status: 200, body: { active: false }.to_json,
                 headers: { "Content-Type" => "application/json" })
  end

  def stub_enable(id)
    stub_request(:post, %r{localhost:4000/internal/merchants/#{MERCHANT_CODE}/payout-recipients/#{id}/enable$})
      .to_return(status: 200, body: { active: true }.to_json,
                 headers: { "Content-Type" => "application/json" })
  end
end
