# frozen_string_literal: true

module Payments
  class TransactionStatsQuery
    def initialize(scope, currency: nil)
      @scope    = scope
      @currency = currency.presence
    end

    def call
      # vol_scope: currency-scoped for amount sums.
      # @scope: currency-neutral for counts — a pending USD payment still counts.
      vol_scope = @currency ? @scope.where(currency: @currency) : @scope

      cleared_statuses  = %w[paid partially_refunded escrow_released]
      mtd_start         = Time.current.beginning_of_month
      cleared_vol_mtd   = vol_scope.where(status: cleared_statuses).where("paid_at >= ?", mtd_start)
      refunded_vol_mtd  = vol_scope.where(status: "refunded").where("paid_at >= ?", mtd_start)
      ever_paid_vol_mtd = vol_scope.where(status: cleared_statuses + %w[refunded]).where("paid_at >= ?", mtd_start)

      cleared_all_mtd    = @scope.where(status: cleared_statuses).where("paid_at >= ?", mtd_start)
      escrow_active_scope = @scope.where(status: %w[escrow_held escrow_disputed])

      {
        volume_mtd:          cleared_vol_mtd.sum(:amount),
        gross_volume_mtd:    ever_paid_vol_mtd.sum(:amount),
        refunded_mtd:        refunded_vol_mtd.sum(:amount),
        volume_currency:     @currency || @scope.pick(:currency) || "GHS",
        transactions_mtd:    cleared_all_mtd.count,
        refunded_count_mtd:  refunded_vol_mtd.count,
        pending:             @scope.where(status: %w[created initiated processing requires_action escrow_held escrow_disputed]).count,
        failed:              @scope.where(status: %w[failed cancelled]).where("created_at >= ?", mtd_start).count,
        escrow_held_count:   escrow_active_scope.count,
        escrow_held_amount:  vol_scope.where(status: %w[escrow_held escrow_disputed]).sum(:amount)
      }
    end
  end
end
