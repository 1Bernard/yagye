# frozen_string_literal: true

module PricingPlans
  class DefaultRequestsController < ApplicationController
    # GET pricing-plans/default-requests/:id/approve-modal
    def approve_modal
      authorize :pricing_plans, :update?
      result = CoreApiClient.new.get_default_request(params[:id])
      return redirect_to pricing_plans_path, alert: "Request not found." unless result.success?

      req = result.body
      if req["requested_by"] == current_user.user_code
        return redirect_to pricing_plan_path(req["plan_id"]),
                           alert: "You submitted this request and cannot also approve it (maker-checker)."
      end

      plan_result    = CoreApiClient.new.get_pricing_plan(req["plan_id"])
      plan           = plan_result.success? ? plan_result.body : {}
      affected_count = plan["affected_count"] || 0

      render PricingPlans::DefaultRequests::ApproveModalView.new(
        request:        req,
        plan:           plan,
        affected_count: affected_count
      )
    end

    # POST pricing-plans/default-requests/:id/approve
    def approve
      authorize :pricing_plans, :update?

      scheduled_at = nil
      date_str = params[:scheduled_at].presence
      if date_str.present?
        begin
          parsed = Date.parse(date_str)
          # Only treat as a scheduled (future) change if it's strictly after today
          scheduled_at = parsed.to_time(:utc).iso8601 if parsed > Date.today
        rescue Date::Error
          # ignore invalid date — treat as immediate
        end
      end

      result = CoreApiClient.new.approve_default_request(
        params[:id], current_user.user_code, scheduled_at: scheduled_at
      )

      if result.success?
        plan_id = result.body["plan_id"] || result.body["id"]
        notice  = if scheduled_at
                    formatted = Date.parse(params[:scheduled_at]).strftime("%-d %B %Y")
                    "Default change approved and scheduled for #{formatted}. Merchants will move to the new rate on that date."
                  else
                    "Platform default approved and effective immediately. All merchants without a custom plan are now on this rate."
                  end
        redirect_to pricing_plan_path(plan_id), notice: notice
      else
        error = result.body&.dig("error") || "unknown"
        msg = case error
              when "sod_violation" then "You cannot approve your own request (maker-checker)."
              when "not_pending"   then "This request is no longer pending."
              when "not_found"     then "Request not found."
              else "Could not approve the request."
              end
        redirect_to pricing_plans_path, alert: msg
      end
    end

    # GET pricing-plans/default-requests/:id/reject-modal
    def reject_modal
      authorize :pricing_plans, :update?
      result = CoreApiClient.new.get_default_request(params[:id])
      return redirect_to pricing_plans_path, alert: "Request not found." unless result.success?

      req = result.body
      if req["requested_by"] == current_user.user_code
        return redirect_to pricing_plan_path(req["plan_id"]),
                           alert: "You submitted this request and cannot also reject it (maker-checker)."
      end

      render UI::ConfirmModal.new(
        title:         "Reject default request",
        body:          "Reject the request to set \"#{req["plan_name"]}\" as the platform default?",
        confirm_path:  reject_default_request_path(params[:id]),
        confirm_label: "Reject",
        danger:        true
      )
    end

    # POST pricing-plans/default-requests/:id/reject
    def reject
      authorize :pricing_plans, :update?
      result = CoreApiClient.new.reject_default_request(
        params[:id], current_user.user_code, reason: params[:reason].presence
      )

      if result.success?
        plan_id = result.body["plan_id"]
        redirect_to pricing_plan_path(plan_id), notice: "Default request rejected."
      else
        error = result.body&.dig("error") || "unknown"
        msg = case error
              when "sod_violation" then "You cannot reject your own request (maker-checker)."
              when "not_pending"   then "This request is no longer pending."
              else "Could not reject the request."
              end
        redirect_to pricing_plans_path, alert: msg
      end
    end
  end
end
