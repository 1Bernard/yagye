# frozen_string_literal: true

module Public
  class LeadsController < ApplicationController
    protect_from_forgery with: :null_session, only: :create
    skip_before_action :authenticate_user!
    skip_after_action  :verify_authorized

    def create
      attrs = lead_params.to_h.symbolize_keys
      result = CoreApiClient.new.create_lead(attrs)

      if result.success?
        lead_code = result.body.dig("data", "lead_code") || result.body["lead_code"]
        render json: { status: "ok", lead_code: lead_code }, status: :created
      else
        error_code = result.body&.dig("error", "code") || "submission_failed"
        message =
          case error_code
          when "validation_failed" then "Please check your details and try again."
          else                          "Something went wrong. Please try again."
          end
        render json: { status: "error", message: message }, status: :unprocessable_entity
      end
    end

    private

    def lead_params
      params.permit(
        :email, :first_name, :last_name, :phone, :country,
        :revenue_band, :job_level, :job_function, :use_case,
        :website_url, :notes, :marketing_opt_in, :source
      )
    end
  end
end
