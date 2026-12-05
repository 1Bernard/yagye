# frozen_string_literal: true

module Merchants
  class WelcomeController < ApplicationController
    skip_after_action :verify_authorized

    def show
      # Read without deleting — allows safe page refresh before the merchant confirms.
      # Keys are only cleared once they POST /welcome/confirm (Go to dashboard).
      unless session[:signup_secret_key].present?
        redirect_to authenticated_root_path and return
      end

      render Merchants::WelcomeView.new(
        secret_key:      session[:signup_secret_key],
        publishable_key: session[:signup_publishable_key].to_s,
        merchant_name:   current_user.active_membership&.merchant_name.to_s,
        mode:            session[:signup_key_mode].presence || "test"
      )
    end

    def confirm
      session.delete(:signup_secret_key)
      session.delete(:signup_publishable_key)
      session.delete(:signup_key_mode)
      redirect_to authenticated_root_path
    end
  end
end
