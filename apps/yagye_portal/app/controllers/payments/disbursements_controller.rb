# frozen_string_literal: true

module Payments
  class DisbursementsController < ApplicationController
    before_action :require_merchant_user!, only: %i[new create]

    def index
      authorize PortalPayout, :index?

      scope = policy_scope(PortalPayout).disbursements
      scope = scope.for_merchant(current_user.merchant_code) unless current_user.internal_staff?
      scope = scope.where(state: params[:state]) if params[:state].present?
      scope = scope.where(mode: Current.mode) if Current.mode.present?

      pagy, disbursements = pagy(scope.order(last_applied_at: :desc), limit: 25)

      result     = CoreApiClient.new.list_payout_recipients(current_user.merchant_code)
      recipients = result.success? ? Array(result.body["data"]).select { |r| r["active"] } : []

      render Payments::Disbursements::IndexView.new(
        disbursements: disbursements,
        pagy:          pagy,
        state_filter:  params[:state],
        stats:         compute_stats(scope),
        recipients:    recipients
      )
    end

    def new
      authorize PortalPayout, :create?
      result     = CoreApiClient.new.list_payout_recipients(current_user.merchant_code)
      recipients = result.success? ? Array(result.body["data"]).select { |r| r["active"] } : []
      render Payments::Disbursements::NewView.new(recipients: recipients, in_drawer: turbo_frame_request?)
    end

    def create
      authorize PortalPayout, :create?

      amount_pence = (params[:amount].to_f * 100).round

      result = CoreApiClient.new.create_disbursement(
        merchant_code: current_user.merchant_code,
        recipient_id:  params[:recipient_id].to_s.strip,
        amount:        amount_pence,
        currency:      "GHS",
        mode:          Current.mode == "live" ? "live" : "simulation",
        initiated_by:  current_user.user_code
      )

      if result.success?
        audit(
          action:        "disbursement.created",
          resource_type: "payout",
          outcome:       "succeeded",
          metadata:      { recipient_id: params[:recipient_id], amount: amount_pence }
        )
        redirect_to disbursements_path, notice: "Disbursement submitted successfully."
      else
        msg = result.body.dig("error", "message").presence || "Could not submit disbursement."
        redirect_to new_disbursement_path, alert: msg
      end
    end

    def show
      scope  = current_user.internal_staff? ? PortalPayout.disbursements : PortalPayout.disbursements.for_merchant(current_user.merchant_code)
      payout = scope.find_by!(payout_code: params[:id])
      authorize payout, :show?, policy_class: PortalPayoutPolicy
      render Payments::Disbursements::ShowView.new(disbursement: payout)
    end

    private

    def require_merchant_user!
      redirect_to disbursements_path unless current_user.merchant_user?
    end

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
