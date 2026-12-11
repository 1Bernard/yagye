# frozen_string_literal: true

module Payments
  class DisbursementsController < ApplicationController
    def index
      authorize PortalPayout, :index?

      scope = policy_scope(PortalPayout).disbursements
      scope = scope.for_merchant(current_user.merchant_code) unless current_user.internal_staff?
      scope = scope.where(state: params[:state]) if params[:state].present?
      scope = scope.where(mode: Current.mode) if Current.mode.present?

      pagy, disbursements = pagy(scope.order(last_applied_at: :desc), limit: 25)

      render Payments::Disbursements::IndexView.new(
        disbursements: disbursements,
        pagy:          pagy,
        state_filter:  params[:state],
        stats:         compute_stats(scope)
      )
    end

    def show
      payout = PortalPayout.disbursements.find_by!(payout_code: params[:id])
      unless current_user.internal_staff?
        raise Pundit::NotAuthorizedError unless payout.merchant_code == current_user.merchant_code
      end
      authorize payout, :show?, policy_class: PortalPayoutPolicy
      render Payments::Disbursements::ShowView.new(disbursement: payout)
    end

    private

    def compute_stats(scope)
      {
        total_paid: scope.where(state: "paid").sum(:amount),
        in_flight:  scope.in_flight.count,
        failed_30d: scope.where(state: %w[failed returned])
                         .where("last_applied_at > ?", 30.days.ago).count,
        currency:   "GHS"
      }
    end
  end
end
