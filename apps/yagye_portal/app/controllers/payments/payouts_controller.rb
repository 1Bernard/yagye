# frozen_string_literal: true

module Payments
  class PayoutsController < ApplicationController
    def index
      authorize PortalSettlement, :index?
      filtered = ::Payouts::PayoutsQuery.new(policy_scope(PortalSettlement)).call(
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
        stats:                  payout_stats(policy_scope(PortalSettlement)),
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
      render Payments::Payouts::ShowView.new(payout: payout)
    end

    def statement
      authorize PortalSettlement, :index?
      payout = find_owned!(PortalSettlement)
      render Payments::Payouts::StatementView.new(payout: payout), layout: false
    end

private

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
