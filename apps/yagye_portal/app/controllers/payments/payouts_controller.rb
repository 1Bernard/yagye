# frozen_string_literal: true

module Payments
  class PayoutsController < ApplicationController
    def index
      authorize PortalSettlement, :index?
      base = mode_scoped_settlements
      filtered = ::Payouts::PayoutsQuery.new(base).call(
        state: params[:state], from: params[:from], to: params[:to], q: params[:q]
      )
      # PayoutsQuery uses GROUP BY — ActiveRecord#count on a grouped relation
      # returns a Hash, not an Integer.  Wrap in a subquery to get a row count.
      count = PortalSettlement.from(filtered.except(:order), :sub).count
      pagy, payouts = pagy(filtered, limit: 25, count: count)
      render Payments::Payouts::IndexView.new(
        payouts:                payouts,
        pagy:                   pagy,
        state_filter:           params[:state],
        query:                  params[:q],
        from:                   params[:from],
        to:                     params[:to],
        view:                   params[:view].presence_in(%w[list grid]) || "list",
        stats:                  payout_stats(mode_scoped_settlements),
        pending_requests_count: pending_requests_count
      )
    end

    def filter
      authorize PortalSettlement, :index?
      render Payments::Payouts::FilterView.new(
        state: params[:state],
        query: params[:q],
        from:  params[:from],
        to:    params[:to]
      )
    end

    def show
      payout = find_owned!(PortalSettlement)
      authorize payout

      # The payouts list groups all provider batches for the same period into one
      # row. The show page must do the same so amounts match what the merchant saw
      # on the list (e.g. GHS 528 aggregate, not GHS 72 for one provider's batch).
      period_base = policy_scope(PortalSettlement).where(
        merchant_code: payout.merchant_code,
        currency:      payout.currency,
        mode:          payout.mode,
        period_start:  payout.period_start,
        period_end:    payout.period_end
      )
      aggregated    = ::Payouts::PayoutsQuery.new(period_base).call.first
      payout_record = aggregated || payout

      # Collect all settlement_codes for this period (one per provider batch),
      # then load every portal_payment stamped with any of them.
      # If no payments carry a settlement_code yet (stamping race or missing
      # settled_at on the Core event), fall back to paid_at within the period.
      settlement_codes = period_base.pluck(:settlement_code)
      payments = policy_scope(Payment)
        .where(settlement_code: settlement_codes)
        .order(paid_at: :asc)

      if payments.none? && payout_record.period_start.present? && payout_record.period_end.present?
        payments = policy_scope(Payment)
          .where(merchant_code: payout_record.merchant_code,
                 mode:          payout_record.mode,
                 currency:      payout_record.currency)
          .where(status: %w[paid partially_refunded refunded])
          .where(paid_at: payout_record.period_start..payout_record.period_end)
          .order(paid_at: :asc)
      end

      render Payments::Payouts::ShowView.new(payout: payout_record, payments: payments)
    end

    def statement
      authorize PortalSettlement, :index?
      payout = find_owned!(PortalSettlement)
      period_base = policy_scope(PortalSettlement).where(
        merchant_code: payout.merchant_code,
        currency:      payout.currency,
        mode:          payout.mode,
        period_start:  payout.period_start,
        period_end:    payout.period_end
      )
      aggregated = ::Payouts::PayoutsQuery.new(period_base).call.first
      render Payments::Payouts::StatementView.new(payout: aggregated || payout), layout: false
    end

private

    def mode_scoped_settlements
      base = policy_scope(PortalSettlement)
      current_user.internal_staff? ? base : base.for_portal_mode(Current.mode || "live")
    end

    def payout_stats(scope)
      merchant_code = current_user.internal_staff? ? nil : current_user.merchant_code
      ::Payouts::PayoutStatsQuery.new(scope, merchant_code: merchant_code).call
    end

    def pending_requests_count
      base = PortalPayoutRequest.pending_review
      base = base.for_merchant(current_user.merchant_code) unless current_user.internal_staff?
      base.count
    end
  end
end
