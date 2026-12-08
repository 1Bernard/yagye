# frozen_string_literal: true

module Merchants
  class WelcomeController < ApplicationController
    skip_after_action :verify_authorized

    def show
      if current_user.internal_staff?
        render_staff_welcome
      else
        render_merchant_welcome
      end
    end

    def confirm
      session.delete(:signup_secret_key)
      session.delete(:signup_publishable_key)
      session.delete(:signup_key_mode)
      session.delete(:totp_just_enrolled_codes)
      session.delete(:totp_recovery_codes)
      redirect_to authenticated_root_path
    end

    private

    def render_staff_welcome
      codes = session[:totp_just_enrolled_codes] || session[:totp_recovery_codes]
      unless codes.present?
        redirect_to authenticated_root_path and return
      end

      render Onboarding::StaffWelcomeView.new(
        current_user:   current_user,
        recovery_codes: codes,
        confirm_path:   welcome_confirm_path,
        csrf_token:     form_authenticity_token,
        showcase:       Onboarding::WelcomeShowcaseBuilder.for_staff(current_user)
      )
    end

    def render_merchant_welcome
      # Read without deleting — allows safe page refresh before the merchant confirms.
      # Keys are only cleared once they POST /welcome/confirm (Go to dashboard).
      unless session[:signup_secret_key].present?
        redirect_to authenticated_root_path and return
      end

      merchant_name = current_user.active_membership&.merchant_name.to_s
      mode          = session[:signup_key_mode].presence || "test"
      portal_mch    = current_user.merchant_code.present? ? PortalMerchant.find_by(merchant_code: current_user.merchant_code) : nil
      country       = portal_mch&.country.to_s.upcase.presence || "GH"
      curr          = Onboarding::WelcomeShowcaseBuilder::COUNTRY_CURRENCY.fetch(
        country,
        Onboarding::WelcomeShowcaseBuilder::DEFAULT_CURRENCY
      )

      render Merchants::WelcomeView.new(
        secret_key:      session[:signup_secret_key],
        publishable_key: session[:signup_publishable_key].to_s,
        merchant_name:   merchant_name,
        user_name:       current_user.full_name,
        mode:            mode,
        sim_msisdn:      curr[:sim_msisdn],
        showcase:        Onboarding::WelcomeShowcaseBuilder.for_merchant(
          current_user,
          merchant_name: merchant_name,
          mode:          mode
        )
      )
    end
  end
end
