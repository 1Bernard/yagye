# frozen_string_literal: true

module Payments
  class SettlementsQuery
    MERCHANT_NAME_SQL = <<~SQL.squish.freeze
      COALESCE(
        NULLIF(portal_merchants.trading_name, ''),
        NULLIF(portal_merchants.legal_name, ''),
        (SELECT NULLIF(mm.merchant_name, '') FROM merchant_memberships mm WHERE mm.merchant_code = portal_settlements.merchant_code ORDER BY mm.created_at DESC LIMIT 1),
        (SELECT COALESCE(NULLIF(pma.trading_name, ''), NULLIF(pma.legal_name, '')) FROM portal_merchant_applications pma WHERE pma.merchant_code = portal_settlements.merchant_code ORDER BY pma.last_applied_at DESC LIMIT 1),
        portal_settlements.merchant_code
      )
    SQL

    def self.with_merchant_name(relation = PortalSettlement.all)
      relation
        .joins("LEFT JOIN portal_merchants ON portal_merchants.merchant_code = portal_settlements.merchant_code")
        .select("portal_settlements.*, #{MERCHANT_NAME_SQL} AS merchant_name")
    end

    def initialize(relation = PortalSettlement.all)
      @relation = relation
    end

    def call(filters = {})
      scoped = @relation
      # Translate portal binary mode → Core 3-value enum stored in portal_settlements.mode.
      # Ops (Current.mode = nil) may pass an explicit mode filter; merchant users always see own mode.
      mode_filter = if Current.mode
                      Current.mode == "live" ? %w[live] : %w[test simulation sandbox]
                    elsif filters[:mode] == "live"
                      %w[live]
                    elsif filters[:mode] == "simulation"
                      %w[test simulation sandbox]
                    end
      scoped = scoped.where(portal_settlements: { mode: mode_filter }) if mode_filter
      scoped = scoped.where(portal_settlements: { state: filters[:state] }) if filters[:state].present?
      scoped = scoped.where("portal_settlements.value_date >= ?", filters[:from]) if filters[:from].present?
      scoped = scoped.where("portal_settlements.value_date <= ?", filters[:to])   if filters[:to].present?
      if filters[:q].present?
        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(filters[:q].to_s.strip)}%"
        scoped = scoped.where(
          "portal_settlements.settlement_code ILIKE :q OR portal_settlements.merchant_code ILIKE :q",
          q: pattern
        )
      end
      scoped.order(
        "portal_settlements.period_end DESC",
        "portal_settlements.merchant_code",
        "portal_settlements.provider_code"
      )
    end
  end
end
