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

      if params[:q].present?
        q = "%#{ActiveRecord::Base.sanitize_sql_like(params[:q].strip)}%"
        scope = scope.where("payout_code ILIKE :q OR recipient_name ILIKE :q", q: q)
      end

      pagy, disbursements = pagy(scope.order(last_applied_at: :desc), limit: 25)

      result     = CoreApiClient.new.list_payout_recipients(current_user.merchant_code)
      recipients = result.success? ? Array(result.body["data"]).select { |r| r["active"] } : []

      render Payments::Disbursements::IndexView.new(
        disbursements: disbursements,
        pagy:          pagy,
        query:         params[:q],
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
        optimistic_upsert_disbursement(result.body, amount_pence)
        redirect_to disbursement_path(result.body["id"]), notice: "Disbursement submitted successfully."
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

    def optimistic_upsert_disbursement(body, amount_pence)
      payout_code = body["id"]
      return if payout_code.blank?

      attrs = {
        payout_code:             payout_code,
        merchant_code:           current_user.merchant_code,
        mode:                    body["mode"],
        state:                   body["state"] || "scheduled",
        amount:                  amount_pence,
        currency:                "GHS",
        destination_type:        body["destination_type"] || "",
        destination_fingerprint: body["destination_fingerprint"] || "",
        scheduled_for:           body["scheduled_for"].presence || Date.today.iso8601,
        is_disbursement:         true,
        recipient_name:          params[:recipient_name].presence,
        last_event_id:           payout_code,
        last_applied_at:         Time.current
      }

      PortalPayout.upsert(attrs, unique_by: :payout_code,
                                 update_only: attrs.keys - [ :payout_code ])
    rescue StandardError => e
      Rails.logger.error("optimistic_disbursement_upsert_failed payout_code=#{body['id']} error=#{e.message}")
    end

    def compute_stats(scope)
      paid_scope = scope.where(state: "paid")
      {
        total_paid:       paid_scope.sum(:amount),
        total_fees_paid:  paid_scope.sum(:fee_amount),
        in_flight:        scope.in_flight.count,
        failed_30d:       scope.where(state: %w[failed returned])
                               .where("last_applied_at > ?", 30.days.ago).count,
        currency:         "GHS"
      }
    end
  end
end
