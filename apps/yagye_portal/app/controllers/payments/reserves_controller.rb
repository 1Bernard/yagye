# frozen_string_literal: true

module Payments
  class ReservesController < ApplicationController
    def index
      authorize :reserve, :index?, policy_class: ReservePolicy
      if Current.mode == "live" && kyb_locked?
        return render Payments::Reserves::IndexView.new(kyb_locked: true, kyb_submitted: kyb_submitted?)
      end
      if Current.mode != "live"
        return render Payments::Reserves::IndexView.new(live_locked: true,
                                                        live_enabled: merchant_live_mode_enabled?)
      end

      client       = CoreApiClient.new
      mc           = current_user.merchant_code
      state_filter = params[:state].presence_in(%w[pending released drawn])
      q            = params[:q].presence
      from         = params[:from].presence
      to           = params[:to].presence
      page         = params[:page].to_i.clamp(1, 9999)

      result     = client.get_reserves(mc, limit: 25, offset: (page - 1) * 25,
                                           state: state_filter, q: q, from: from, to: to)
      forecast_r = client.get_reserve_forecast(mc)

      data     = result.success? ? result.body : {}
      forecast = forecast_r.success? ? forecast_r.body : {}

      render Payments::Reserves::IndexView.new(
        policy:       data["policy"],
        summary:      data["summary"] || {},
        holds:        data["holds"]   || [],
        forecast:     forecast,
        state_filter: state_filter,
        q:            q,
        from:         from,
        to:           to,
        page:         page,
        total:        data.dig("meta", "total").to_i
      )
    end

    private

    def kyb_locked?
      !current_user.internal_staff? && (current_user.merchant_tier || 0) < 3
    end

    def kyb_submitted?
      !current_user.internal_staff? && (current_user.merchant_tier || 0) >= 2
    end

    def merchant_live_mode_enabled?
      return false unless current_user.merchant_user?
      PortalMerchant.find_for(current_user.merchant_code)&.live_mode_enabled? || false
    end

    public

    def acknowledge
      authorize :reserve, :acknowledge?, policy_class: ReservePolicy

      result = CoreApiClient.new.acknowledge_reserve_policy(
        params[:id],
        acknowledged_by: current_user.user_code
      )

      if result.success?
        AuditLog.record(
          actor:         current_user,
          action:        "reserve_policy.acknowledged",
          resource_type: "merchant",
          resource_code: current_user.merchant_code,
          outcome:       "succeeded"
        )
        redirect_to reserves_path,
                    notice: "Reserve policy acknowledged. Funds will be withheld from your next settlement."
      else
        redirect_to reserves_path, alert: result.error_message
      end
    end
  end
end
