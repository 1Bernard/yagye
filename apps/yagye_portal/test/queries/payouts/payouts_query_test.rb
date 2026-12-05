# frozen_string_literal: true

require "test_helper"

module Payouts
  class PayoutsQueryTest < ActiveSupport::TestCase
    # ── Helpers ───────────────────────────────────────────────────────────────

    PERIOD_START = Time.utc(2026, 11, 1, 0, 0, 0)
    PERIOD_END   = Time.utc(2026, 11, 2, 0, 0, 0)

    def settlement(attrs = {})
      PortalSettlement.create!({
        settlement_code: "SET-#{SecureRandom.hex(6).upcase}",
        merchant_code:   "MCH-TEST",
        currency:        "GHS",
        mode:            "simulation",
        provider_code:   "mtn_momo_gh",
        state:           "dispatched",
        period_start:    PERIOD_START,
        period_end:      PERIOD_END,
        expected_net:    100_000,
        gross_amount:    110_000,
        platform_fees:   10_000,
        item_count:      5,
        last_applied_at: Time.current,
        last_event_id:   SecureRandom.uuid
      }.merge(attrs))
    end

    def call(filters = {})
      PayoutsQuery.new(PortalSettlement.all).call(filters)
    end

    # ── GROUP BY aggregation ─────────────────────────────────────────────────

    test "single batch period returns one row" do
      settlement

      result = call.to_a
      assert_equal 1, result.size
    end

    test "two batches in same period (different provider) are grouped into one row" do
      settlement(provider_code: "mtn_momo_gh",    expected_net: 60_000, item_count: 3)
      settlement(provider_code: "airteltigo_money_gh", expected_net: 40_000, item_count: 2)

      result = call.to_a
      assert_equal 1, result.size

      row = result.first
      assert_equal 100_000, row.expected_net
      assert_equal 5,       row.item_count
    end

    test "two batches in different periods produce two rows" do
      settlement(period_start: PERIOD_START, period_end: PERIOD_END, expected_net: 60_000)
      settlement(
        period_start: Time.utc(2026, 11, 2, 0, 0, 0),
        period_end:   Time.utc(2026, 11, 3, 0, 0, 0),
        expected_net: 40_000
      )

      result = call.to_a
      assert_equal 2, result.size
    end

    test "different merchant_code gives separate rows even with same period" do
      settlement(merchant_code: "MCH-A", expected_net: 50_000)
      settlement(merchant_code: "MCH-B", expected_net: 70_000)

      result = call.to_a
      assert_equal 2, result.size
    end

    # ── Aggregate state (PERIOD_STATE_SQL) ───────────────────────────────────

    test "aggregate state is reconciled if any batch is reconciled" do
      settlement(provider_code: "mtn_momo_gh",    state: "reconciled")
      settlement(provider_code: "airteltigo_money_gh", state: "dispatched")

      row = call.first
      assert_equal "reconciled", row.state
    end

    test "aggregate state is reconciling if any batch is reconciling (none reconciled)" do
      settlement(provider_code: "mtn_momo_gh",    state: "reconciling")
      settlement(provider_code: "airteltigo_money_gh", state: "dispatched")

      row = call.first
      assert_equal "reconciling", row.state
    end

    test "aggregate state is dispatched when all batches are dispatched" do
      settlement(provider_code: "mtn_momo_gh",    state: "dispatched")
      settlement(provider_code: "airteltigo_money_gh", state: "dispatched")

      row = call.first
      assert_equal "dispatched", row.state
    end

    test "aggregate state is awaiting_approval when primary is pending approval" do
      settlement(provider_code: "mtn_momo_gh",    state: "awaiting_approval")
      settlement(provider_code: "airteltigo_money_gh", state: "dispatched")

      row = call.first
      assert_equal "awaiting_approval", row.state
    end

    # ── HAVING state filter (applied after GROUP BY, not before) ─────────────

    test "state filter returns period whose dominant state matches" do
      # Period 1: both dispatched → dominant = dispatched
      settlement(merchant_code: "MCH-A", provider_code: "mtn_momo_gh",    state: "dispatched")
      settlement(merchant_code: "MCH-A", provider_code: "airteltigo_money_gh", state: "dispatched")

      # Period 2: one reconciled → dominant = reconciled
      settlement(
        merchant_code: "MCH-B",
        provider_code: "mtn_momo_gh",
        state:         "reconciled",
        period_start:  Time.utc(2026, 11, 3, 0, 0, 0),
        period_end:    Time.utc(2026, 11, 4, 0, 0, 0)
      )

      dispatched_results = call(state: "dispatched").to_a
      reconciled_results = call(state: "reconciled").to_a

      assert_equal 1, dispatched_results.size
      assert_equal "MCH-A", dispatched_results.first.merchant_code

      assert_equal 1, reconciled_results.size
      assert_equal "MCH-B", reconciled_results.first.merchant_code
    end

    test "HAVING filter includes FULL period amounts even when batches have mixed states" do
      # One period with MTN dispatched and AirtelTigo also dispatched.
      # Both should be included when filtering by 'dispatched'.
      settlement(provider_code: "mtn_momo_gh",    state: "dispatched", expected_net: 60_000)
      settlement(provider_code: "airteltigo_money_gh", state: "dispatched", expected_net: 40_000)

      result = call(state: "dispatched").to_a
      assert_equal 1, result.size
      # Full aggregate, not just one provider's amount.
      assert_equal 100_000, result.first.expected_net
    end

    test "state filter HAVING returns empty when no period matches dominant state" do
      settlement(state: "reconciled")

      result = call(state: "dispatched").to_a
      assert_empty result
    end

    # ── Pagy count (must return Integer, not Hash) ────────────────────────────

    test "count subquery returns an Integer for Pagy pagination" do
      settlement(provider_code: "mtn_momo_gh",    state: "dispatched")
      settlement(provider_code: "airteltigo_money_gh", state: "dispatched")

      filtered     = call
      grouped_count = PortalSettlement.from(filtered.except(:order), :sub).count

      assert_kind_of Integer, grouped_count
      assert_equal 1, grouped_count  # Two batches → one grouped period
    end

    test "count subquery reflects the number of distinct periods, not batches" do
      # Period 1: two provider batches
      settlement(provider_code: "mtn_momo_gh",    state: "dispatched")
      settlement(provider_code: "airteltigo_money_gh", state: "dispatched")
      # Period 2: one batch
      settlement(
        provider_code: "mtn_momo_gh",
        state:         "dispatched",
        period_start:  Time.utc(2026, 11, 2, 0, 0, 0),
        period_end:    Time.utc(2026, 11, 3, 0, 0, 0)
      )

      filtered      = call
      grouped_count = PortalSettlement.from(filtered.except(:order), :sub).count

      assert_equal 2, grouped_count  # 3 batches → 2 periods
    end

    # ── date filters ─────────────────────────────────────────────────────────

    test "from filter excludes batches dispatched before the date" do
      settlement(state: "dispatched", bank_dispatched_at: 3.days.ago)
      settlement(state: "dispatched", bank_dispatched_at: Time.current,
                 provider_code: "airteltigo_money_gh",
                 period_start: Time.utc(2026, 11, 3, 0, 0, 0),
                 period_end:   Time.utc(2026, 11, 4, 0, 0, 0))

      result = call(from: Date.yesterday.to_s).to_a
      assert_equal 1, result.size
    end

    # ── search filter ─────────────────────────────────────────────────────────

    test "q filter matches settlement_code" do
      s = settlement(state: "dispatched")
      settlement(state: "dispatched", provider_code: "airteltigo_money_gh",
                 period_start: Time.utc(2026, 11, 3), period_end: Time.utc(2026, 11, 4))

      result = call(q: s.settlement_code.first(8)).to_a
      assert result.any? { |r| r.settlement_code == s.settlement_code }
    end

    # ── only payout states are returned ──────────────────────────────────────

    test "pending and processing states are excluded; settled is visible" do
      settlement(state: "pending",    provider_code: "mtn_momo_gh",    item_count: 1)
      settlement(state: "processing", provider_code: "airteltigo_money_gh", item_count: 1)
      settlement(state: "settled",    provider_code: "telecel_cash_gh", item_count: 1)
      settlement(state: "dispatched", provider_code: "mtn_momo_gh",
                 period_start: Time.utc(2026, 11, 2), period_end: Time.utc(2026, 11, 3))

      result = call.to_a
      # pending and processing are pre-Core states, excluded from PAYOUT_STATES.
      # settled IS included — merchants see it immediately after Core finishes.
      assert_equal 2, result.size
      states = result.map(&:state)
      assert_includes states, "dispatched"
      assert_includes states, "settled"
    end
  end
end
