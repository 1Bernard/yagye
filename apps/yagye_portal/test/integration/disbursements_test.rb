# frozen_string_literal: true

require "test_helper"
require "support/integration_helpers"

class DisbursementsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include IntegrationHelpers
  include WebMock::API

  MERCHANT_CODE = IntegrationHelpers::DEMO_MERCHANT_CODE

  ACTIVE_RECIPIENT = {
    "id"             => "prc_abc123",
    "recipient_name" => "Driver Kwame",
    "kind"           => "mobile_money",
    "label"          => "Driver #1",
    "active"         => true
  }.freeze

  def setup
    WebMock.disable_net_connect!(allow_localhost: true)
    @owner     = create_merchant_user_with_role("merchant_owner")
    @finance   = create_merchant_user_with_role("merchant_finance")
    @developer = create_merchant_user_with_role("merchant_developer")
  end

  # ── Index ───────────────────────────────────────────────────────────────────

  test "merchant_owner can view disbursements" do
    stub_recipients([ACTIVE_RECIPIENT])
    sign_in @owner
    get "/disbursements"
    assert_response :success
  end

  test "merchant_finance can view disbursements" do
    stub_recipients([ACTIVE_RECIPIENT])
    sign_in @finance
    get "/disbursements"
    assert_response :success
  end

  test "merchant_developer cannot view disbursements" do
    sign_in @developer
    get "/disbursements"
    assert_redirected_to root_path
  end

  # ── New (drawer form) ────────────────────────────────────────────────────────

  test "merchant_owner sees new disbursement form with active recipients" do
    stub_recipients([ACTIVE_RECIPIENT])
    sign_in @owner
    get "/disbursements/new"
    assert_response :success
    assert_select "select[name='recipient_id']"
    assert_select "option[value='prc_abc123']"
  end

  test "merchant_finance can access new disbursement form" do
    stub_recipients([ACTIVE_RECIPIENT])
    sign_in @finance
    get "/disbursements/new"
    assert_response :success
  end

  test "merchant_developer cannot access new disbursement form" do
    sign_in @developer
    get "/disbursements/new"
    assert_redirected_to root_path
  end

  test "new form shows empty state when no active recipients" do
    stub_recipients([])
    sign_in @owner
    get "/disbursements/new"
    assert_response :success
    assert_select "a[href='#{payout_recipients_path}']"
  end

  # ── Create ──────────────────────────────────────────────────────────────────

  test "merchant_owner can submit disbursement" do
    stub_create_disbursement(id: "pay_xyz", state: "scheduled", is_disbursement: true)
    sign_in @owner
    post "/disbursements", params: {
      recipient_id: "prc_abc123",
      amount:       "50.00"
    }
    assert_redirected_to disbursement_path("pay_xyz")
    assert_equal "Disbursement submitted successfully.", flash[:notice]
  end

  test "merchant_finance can submit disbursement" do
    stub_create_disbursement(id: "pay_xyz", state: "scheduled", is_disbursement: true)
    sign_in @finance
    post "/disbursements", params: {
      recipient_id: "prc_abc123",
      amount:       "25.00"
    }
    assert_redirected_to disbursement_path("pay_xyz")
  end

  test "merchant_developer cannot submit disbursement" do
    sign_in @developer
    post "/disbursements", params: { recipient_id: "prc_abc123", amount: "50.00" }
    assert_redirected_to root_path
  end

  test "redirects with alert when core returns error" do
    stub_create_disbursement_error("recipient_not_found", "Recipient not found or inactive")
    sign_in @owner
    post "/disbursements", params: {
      recipient_id: "prc_bad",
      amount:       "50.00"
    }
    assert_redirected_to new_disbursement_path
    assert_match "Recipient not found", flash[:alert]
  end

  test "amount is converted to pence before sending to core" do
    stub = stub_create_disbursement(id: "pay_xyz", state: "scheduled", is_disbursement: true)
    sign_in @owner
    post "/disbursements", params: { recipient_id: "prc_abc123", amount: "12.50" }
    assert_requested stub
    recorded = WebMock::RequestRegistry.instance.requested_signatures.hash.keys.last
    assert_equal 1250, JSON.parse(recorded.body)["amount"]
  end

  # ── Show ────────────────────────────────────────────────────────────────────

  test "merchant_owner can view a disbursement detail" do
    payout = create_disbursement_payout
    sign_in @owner
    get "/disbursements/#{payout.payout_code}"
    assert_response :success
  end

  test "merchant cannot view another merchant's disbursement" do
    other_payout = create_disbursement_payout(merchant_code: "MCH_other")
    sign_in @owner
    get "/disbursements/#{other_payout.payout_code}"
    assert_response :not_found
  end

  private

  def stub_recipients(recipients)
    stub_request(:get, %r{localhost:4000/internal/merchants/#{MERCHANT_CODE}/payout-recipients})
      .to_return(status: 200,
                 body: { object: "list", data: recipients }.to_json,
                 headers: { "Content-Type" => "application/json" })
  end

  def stub_create_disbursement(attrs)
    stub_request(:post, %r{localhost:4000/internal/merchants/#{MERCHANT_CODE}/payouts})
      .to_return(status: 201, body: attrs.to_json,
                 headers: { "Content-Type" => "application/json" })
  end

  def stub_create_disbursement_error(code, message)
    stub_request(:post, %r{localhost:4000/internal/merchants/#{MERCHANT_CODE}/payouts})
      .to_return(status: 422,
                 body: { error: { code: code, message: message } }.to_json,
                 headers: { "Content-Type" => "application/json" })
  end

  def create_disbursement_payout(merchant_code: MERCHANT_CODE)
    PortalPayout.create!(
      payout_code:             "pay_#{SecureRandom.hex(6)}",
      merchant_code:           merchant_code,
      amount:                  5000,
      currency:                "GHS",
      state:                   "paid",
      mode:                    "simulation",
      is_disbursement:         true,
      recipient_name:          "Driver Kwame",
      last_applied_at:         Time.current,
      destination_fingerprint: "disbursement-#{SecureRandom.hex(8)}",
      destination_type:        "mobile_money",
      last_event_id:           "evt_#{SecureRandom.hex(8)}",
      scheduled_for:           Date.today
    )
  end
end
