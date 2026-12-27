# frozen_string_literal: true

module Payments
  # Read-only query object for the payments list.
  # Receives a policy-scoped relation from the controller so tenancy is
  # already applied before any filter runs.
  class TransactionsQuery
    # Enriches a payments relation with the merchant trading name.
    # Used by ops views; safe to skip for merchant-scoped queries.
    MERCHANT_NAME_SQL = <<~SQL.squish.freeze
      COALESCE(
        NULLIF(portal_merchants.trading_name, ''),
        NULLIF(portal_merchants.legal_name, ''),
        (SELECT NULLIF(mm.merchant_name, '') FROM merchant_memberships mm WHERE mm.merchant_code = portal_payments.merchant_code ORDER BY mm.created_at DESC LIMIT 1),
        (SELECT COALESCE(NULLIF(pma.trading_name, ''), NULLIF(pma.legal_name, '')) FROM portal_merchant_applications pma WHERE pma.merchant_code = portal_payments.merchant_code ORDER BY pma.last_applied_at DESC LIMIT 1),
        portal_payments.merchant_code
      )
    SQL

    def self.with_merchant_name(relation = Payment.all)
      relation
        .joins("LEFT JOIN portal_merchants ON portal_merchants.merchant_code = portal_payments.merchant_code")
        .select("portal_payments.*, #{MERCHANT_NAME_SQL} AS merchant_name")
    end

    def initialize(relation = Payment.all)
      @relation = relation
    end

    DEFAULT_WINDOW_DAYS = 30

    def call(filters = {})
      scoped = @relation
      if Current.mode.present?
        scoped = scoped.for_portal_mode(Current.mode)
      else
        mode_val = filters[:mode].presence_in(%w[live simulation test all]) || "live"
        if mode_val == "live"
          scoped = scoped.where(portal_payments: { mode: "live" })
        elsif mode_val.in?(%w[simulation test])
          scoped = scoped.where(portal_payments: { mode: Payment::TEST_MODES })
        end
      end
      scoped = scoped.by_status(filters[:status])                                         if filters[:status].present?
      scoped = scoped.search_ref(filters[:q])                                            if filters[:q].present?
      scoped = scoped.where(portal_payments: { currency: filters[:currency] })           if filters[:currency].present?
      scoped = scoped.where(portal_payments: { provider: filters[:provider] })           if filters[:provider].present?
      scoped = scoped.where(portal_payments: { payment_method: filters[:method] })       if filters[:method].present?
      scoped = scoped.where(portal_payments: { risk_decision: filters[:risk] })          if filters[:risk].present?
      if filters[:amount_min].present?
        scoped = scoped.where("portal_payments.amount >= ?", (filters[:amount_min].to_f * 100).round)
      end
      if filters[:amount_max].present?
        scoped = scoped.where("portal_payments.amount <= ?", (filters[:amount_max].to_f * 100).round)
      end
      scoped = apply_date_window(scoped, filters)
      scoped.recent
    end

    private

    def apply_date_window(scope, filters)
      case filters[:date_op].to_s
      when "last"
        n    = filters[:date_last_n].to_i.clamp(1, 999)
        unit = filters[:date_last_unit].presence_in(%w[days weeks months]) || "days"
        scope.where("portal_payments.created_at >= ?", n.send(unit).ago.beginning_of_day)
      when "on_or_after"
        filter_date(scope, :from, filters[:from])
      when "before_or_on"
        filter_date(scope, :to, filters[:to])
      else
        # "between" and default (blank) both use from/to with a default floor
        from_scope = filter_date(scope, :from, filters[:from])
        to_scope   = filter_date(from_scope, :to, filters[:to])
        if filters[:from].blank? && filters[:to].blank?
          to_scope.where("portal_payments.created_at >= ?", DEFAULT_WINDOW_DAYS.days.ago.beginning_of_day)
        else
          to_scope
        end
      end
    end

    def filter_date(scope, bound, value)
      return scope if value.blank?
      date = Date.parse(value)
      bound == :from ? scope.where("portal_payments.created_at >= ?", date.beginning_of_day)
                     : scope.where("portal_payments.created_at <= ?", date.end_of_day)
    rescue ArgumentError
      scope
    end
  end
end
