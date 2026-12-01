# frozen_string_literal: true

module Payouts
  # Computes a merchant's accumulated payout balance — payments collected since
  # the last completed settlement dispatch — and pairs it with the next scheduled
  # payout date.
  #
  # "Balance" = sum of net_amount for paid payments that post-date the last
  # dispatched PortalSettlement's bank_dispatched_at. If no dispatched settlement
  # exists the cycle start defaults to the beginning of the current month.
  class BalanceSummaryQuery
    def initialize(payment_relation, payout_relation, settlement_relation: nil)
      @payment_relation    = payment_relation
      @payout_relation     = payout_relation
      @settlement_relation = settlement_relation || PortalSettlement.none
    end

    def call
      if Current.mode.present?
        @payment_relation    = @payment_relation.where(mode: Current.mode)
        @payout_relation     = @payout_relation.where(mode: Current.mode)
        @settlement_relation = @settlement_relation.where(mode: Current.mode)
      end

      cycle_start = last_dispatched_settlement_date || Time.current.beginning_of_month
      next_payout = next_scheduled_payout

      accumulated = @payment_relation.where(status: "paid").where("paid_at >= ?", cycle_start)
      count       = accumulated.count
      return nil if count.zero? && next_payout.nil?

      gross    = accumulated.sum(:amount)
      net      = accumulated.sum("COALESCE(net_amount, amount - COALESCE(fee_amount, 0))")
      currency = accumulated.pick(:currency) || "GHS"

      {
        balance:            net,
        gross:              gross,
        payment_count:      count,
        currency:           currency,
        cycle_start:        cycle_start,
        next_payout_date:   next_payout&.scheduled_for,
        next_payout_amount: next_payout&.amount,
        next_payout_state:  next_payout&.state
      }
    end

    private

    # Anchors the cycle on the most recent bank dispatch — when funds were
    # actually transferred to the merchant's account.
    def last_dispatched_settlement_date
      @settlement_relation
        .where(state: %w[dispatched reconciling reconciled])
        .order(bank_dispatched_at: :desc)
        .pick(:bank_dispatched_at)
        &.beginning_of_day
    end

    def next_scheduled_payout
      @payout_relation
        .in_flight
        .where("scheduled_for >= ?", Date.today)
        .order(scheduled_for: :asc)
        .first
    end
  end
end
