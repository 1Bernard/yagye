# frozen_string_literal: true

module Payments
  class DisputesQuery
    TAB_STATUSES = {
      "open" => Dispute::OPEN_STATUSES,
      "won"  => %w[won],
      "lost" => %w[lost]
    }.freeze

    def initialize(relation = Dispute.all)
      @relation = relation
    end

    def call(filters = {})
      scope = @relation.recent
      if Current.mode.present?
        scope = scope_by_mode(scope, Current.mode == "live" ? "live" : "simulation")
      elsif filters[:mode].present? && filters[:mode] != "all"
        scope = scope_by_mode(scope, filters[:mode])
      end
      scope = scope.where(portal_disputes: { status: TAB_STATUSES[filters[:tab]] }) if TAB_STATUSES.key?(filters[:tab])
      scope = scope.where("portal_disputes.reference ILIKE ? OR portal_disputes.payment_reference ILIKE ?",
                          "%#{sanitize(filters[:query])}%",
                          "%#{sanitize(filters[:query])}%") if filters[:query].present?
      scope = scope.where(portal_disputes: { reason: filters[:reason] }) if filters[:reason].present?
      scope = scope.where("portal_disputes.opened_at >= ?", filters[:date_from]) if filters[:date_from].present?
      scope = scope.where("portal_disputes.opened_at <= ?", filters[:date_to])   if filters[:date_to].present?
      scope
    end

    def self.scope_by_mode(relation, mode)
      new(relation).send(:scope_by_mode, relation, mode)
    end

    private

    def scope_by_mode(scope, mode)
      joined = scope.joins("LEFT JOIN portal_payments ON portal_payments.core_payment_id = portal_disputes.core_payment_id")
      if mode == "live"
        joined.where("portal_payments.mode = 'live'")
      elsif mode.in?(%w[simulation test])
        joined.where("portal_payments.mode IN ('test', 'simulation', 'sandbox') OR portal_payments.mode IS NULL")
      else
        scope
      end
    end

    def sanitize(value)
      ActiveRecord::Base.sanitize_sql_like(value.to_s)
    end
  end
end
