# frozen_string_literal: true

module Merchants
  class WelcomeController < ApplicationController
    skip_after_action :verify_authorized

    def show
      secret_key      = session.delete(:signup_secret_key)
      publishable_key = session.delete(:signup_publishable_key)

      unless secret_key.present?
        redirect_to authenticated_root_path and return
      end

      render Merchants::WelcomeView.new(
        secret_key:      secret_key,
        publishable_key: publishable_key.to_s,
        merchant_name:   current_user.active_membership&.merchant_name.to_s
      )
    end
  end
end
