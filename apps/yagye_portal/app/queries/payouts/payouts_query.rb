# frozen_string_literal: true

module Payouts
  class PayoutsQuery
    def initialize(relation = PortalPayout.all)
      @relation = relation
    end

    def call(filters = {})
      scoped = @relation
      scoped = scoped.where(state: filters[:state])                           if filters[:state].present?
      scoped = scoped.where("created_at >= ?", filters[:from])                if filters[:from].present?
      scoped = scoped.where("created_at <= ?", filters[:to])                  if filters[:to].present?
      if filters[:q].present?
        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(filters[:q].to_s.strip)}%"
        scoped = scoped.where(
          "portal_payouts.payout_code ILIKE :q OR portal_payouts.merchant_code ILIKE :q OR portal_payouts.destination_type ILIKE :q",
          q: pattern
        )
      end
      scoped.order(last_applied_at: :desc)
    end
  end
end
