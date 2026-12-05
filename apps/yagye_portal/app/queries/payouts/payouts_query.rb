# frozen_string_literal: true

module Payouts
  # Merchant-facing payout history. Includes `settled` (batch queued for
  # dispatch) so the period row appears as soon as Core finishes processing —
  # merchants are not left with a black hole between capture and wire.
  # Settlement Batches (the per-provider ops pipeline) is internal_staff only.
  #
  # Groups all provider batches for the same (merchant, currency, mode, period)
  # into one row — the merchant sees one payout entry per settlement period
  # regardless of how many MoMo networks processed payments in that period.
  class PayoutsQuery
    PAYOUT_STATES = %w[settled awaiting_approval dispatched reconciling reconciled dispatch_rejected failed].freeze

    # Rolls up multiple provider batches into the dominant state for the period.
    # Priority: reconciled > reconciling > awaiting_approval > dispatched >
    #           dispatch_rejected > settled > anything else.
    PERIOD_STATE_SQL = <<~SQL.squish.freeze
      CASE
        WHEN BOOL_OR(state = 'reconciled')        THEN 'reconciled'
        WHEN BOOL_OR(state = 'reconciling')       THEN 'reconciling'
        WHEN BOOL_OR(state = 'awaiting_approval') THEN 'awaiting_approval'
        WHEN BOOL_OR(state = 'dispatched')        THEN 'dispatched'
        WHEN BOOL_OR(state = 'dispatch_rejected') THEN 'dispatch_rejected'
        WHEN BOOL_OR(state = 'settled')           THEN 'settled'
        ELSE MAX(state)
      END
    SQL

    def initialize(relation = PortalSettlement.all)
      @relation = relation
    end

    def call(filters = {})
      scoped = @relation.where(state: PAYOUT_STATES)
      # State filter is applied as HAVING on the aggregate, not WHERE on individual
      # batch rows — ensures a period with mixed provider states still shows full
      # amounts (all batches included) and is filtered by its dominant state.
      scoped = scoped.having("(#{PERIOD_STATE_SQL}) = ?", filters[:state]) if filters[:state].present?
      scoped = scoped.where("bank_dispatched_at >= ?", filters[:from]) if filters[:from].present?
      scoped = scoped.where("bank_dispatched_at <= ?", filters[:to])   if filters[:to].present?
      if filters[:q].present?
        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(filters[:q].to_s.strip)}%"
        scoped = scoped.where(
          "portal_settlements.settlement_code ILIKE :q OR portal_settlements.merchant_code ILIKE :q OR portal_settlements.bank_dispatch_ref ILIKE :q",
          q: pattern
        )
      end

      scoped
        .select(
          "MIN(settlement_code)                              AS settlement_code",
          "merchant_code",
          "currency",
          "mode",
          "period_start",
          "period_end",
          "(#{PERIOD_STATE_SQL})                            AS state",
          "MAX(bank_dispatch_ref)                           AS bank_dispatch_ref",
          "MAX(bank_dispatched_at)                          AS bank_dispatched_at",
          "MAX(value_date)                                  AS value_date",
          "SUM(COALESCE(expected_net, 0))                   AS expected_net",
          "SUM(COALESCE(gross_amount, 0))                   AS gross_amount",
          "SUM(COALESCE(platform_fees, 0))                  AS platform_fees",
          "SUM(COALESCE(item_count, 0))                     AS item_count",
          "MAX(last_applied_at)                             AS last_applied_at",
          "MAX(dispatch_rejection_reason)                   AS dispatch_rejection_reason"
        )
        .group("merchant_code, currency, mode, period_start, period_end")
        .order("MAX(last_applied_at) DESC")
    end
  end
end
