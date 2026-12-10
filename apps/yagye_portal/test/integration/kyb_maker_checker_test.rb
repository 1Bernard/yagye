# frozen_string_literal: true

require "test_helper"
require "support/integration_helpers"

# ── KYB Maker-Checker (Recommendation → Approval) Test ───────────────────────
#
# Industry-standard 4-eyes principle for KYB approvals:
#   - Analyst submits recommendation (with a note)
#   - A *different* manager approves
#   - The recommender cannot approve their own recommendation
#
# Valid flow:
#   analyst recommends → manager (different person) approves  ✓
#
# Blocked flows:
#   manager recommends → same manager approves                ✗
#   analyst recommends → same analyst tries to approve        ✗ (no approve permission)
#   empty note → recommendation blocked                       ✗

class KybMakerCheckerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include IntegrationHelpers
  include WebMock::API

  setup do
    WebMock.disable_net_connect!(allow_localhost: true)

    # NOTE: @app is reserved in ActionDispatch::IntegrationTest (the Rack app reference)
    # Use @kyb_app to avoid overwriting it.
    @kyb_app = create(:portal_merchant_application, status: "under_review", merchant_code: nil)

    @analyst = create_internal_user_with_role("compliance_analyst")
    @manager = create_internal_user_with_role("compliance_manager")

    # Assign analyst as the reviewer (SoD: manager cannot be reviewer and approver)
    @kyb_app.update!(reviewed_by: @analyst.user_code)
  end

  # ── Recommend ────────────────────────────────────────────────────────────────

  test "compliance_analyst can submit a recommendation with a note" do
    sign_in @analyst
    post "/kyb-reviews/#{@kyb_app.id}/recommend",
         params: { recommendation_note: "All documents look authentic and valid." }

    assert_redirected_to "/kyb-reviews/#{@kyb_app.id}"
    @kyb_app.reload
    assert_equal @analyst.user_code, @kyb_app.recommended_by
    assert_not_nil @kyb_app.recommended_at
    assert_equal "All documents look authentic and valid.", @kyb_app.recommendation_note
  end

  test "compliance_manager can submit a recommendation" do
    sign_in @manager
    post "/kyb-reviews/#{@kyb_app.id}/recommend",
         params: { recommendation_note: "Reviewed and approved by manager." }

    assert_redirected_to "/kyb-reviews/#{@kyb_app.id}"
    @kyb_app.reload
    assert_equal @manager.user_code, @kyb_app.recommended_by
  end

  test "recommendation is rejected when note is blank" do
    sign_in @analyst
    post "/kyb-reviews/#{@kyb_app.id}/recommend",
         params: { recommendation_note: "   " }

    assert_redirected_to "/kyb-reviews/#{@kyb_app.id}"
    follow_redirect!
    assert_match "recommendation note is required", response.body
    @kyb_app.reload
    assert_nil @kyb_app.recommended_by
  end

  test "unauthenticated user cannot submit a recommendation" do
    post "/kyb-reviews/#{@kyb_app.id}/recommend",
         params: { recommendation_note: "Should not go through." }

    # Devise redirects unauthenticated to sign-in
    assert_includes [302, 303], response.status
    @kyb_app.reload
    assert_nil @kyb_app.recommended_by
  end

  # ── SoD: cannot approve own recommendation ───────────────────────────────────

  test "compliance_manager cannot approve their own recommendation" do
    # Manager recommends
    @kyb_app.update!(
      recommended_by:      @manager.user_code,
      recommended_at:      Time.current,
      recommendation_note: "I recommend approval."
    )

    sign_in @manager
    # Approval attempt — should be blocked (ready? returns false due to SoD)
    post "/kyb-reviews/#{@kyb_app.id}/approve"

    # Should redirect (the approve action checks readiness and redirects with alert)
    assert_includes [302, 303], response.status
    @kyb_app.reload
    assert_not_equal "approved", @kyb_app.status
  end
end
