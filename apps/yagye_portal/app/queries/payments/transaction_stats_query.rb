# frozen_string_literal: true

module Payments
  class TransactionStatsQuery
    def initialize(scope)
      @scope = scope
    end

    def call
      mtd_start     = Time.current.beginning_of_month
      ever_paid_mtd = @scope.where(status: %w[paid refunded partially_refunded]).where("paid_at >= ?", mtd_start)
      cleared_mtd   = @scope.where(status: %w[paid partially_refunded]).where("paid_at >= ?", mtd_start)
      refunded_mtd  = @scope.where(status: "refunded").where("paid_at >= ?", mtd_start)
      {
        volume_mtd:         cleared_mtd.sum(:amount),
        gross_volume_mtd:   ever_paid_mtd.sum(:amount),
        refunded_mtd:       refunded_mtd.sum(:amount),
        volume_currency:    @scope.pick(:currency) || "GHS",
        transactions_mtd:   cleared_mtd.count,
        refunded_count_mtd: refunded_mtd.count,
        pending:            @scope.where(status: %w[created processing requires_action]).count,
        failed:             @scope.where(status: %w[failed cancelled]).count
      }
    end
  end
end
