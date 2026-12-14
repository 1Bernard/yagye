# frozen_string_literal: true

module Merchants
  class CheckoutMethodsController < ApplicationController
    before_action :load_application

    VALID_METHODS = %w[mobile_money card bank_transfer].freeze

    def show
      authorize :merchants, :settlement_controls?
      result = CoreApiClient.new.get_checkout_config(@app.merchant_code)
      config = result.success? ? result.body : {}
      render Merchants::CheckoutMethodsView.new(application: @app, config: config)
    end

    def update
      authorize :merchants, :settlement_controls?

      selected = Array(params[:allowed_methods]).select { |m| VALID_METHODS.include?(m) }

      if selected.empty?
        result = CoreApiClient.new.get_checkout_config(@app.merchant_code)
        config = result.success? ? result.body : {}
        return render Merchants::CheckoutMethodsView.new(
          application: @app,
          config: config,
          error: "At least one payment method must be enabled."
        ), status: :unprocessable_entity
      end

      result = CoreApiClient.new.update_checkout_config(@app.merchant_code, allowed_methods: selected)

      if result.success?
        redirect_to merchant_checkout_methods_path(@app),
                    notice: "Payment methods updated."
      else
        redirect_to merchant_checkout_methods_path(@app),
                    alert: result.error_message || "Could not update payment methods."
      end
    end

    private

    def load_application
      @app = find_owned!(PortalMerchantApplication)
      return if @app.merchant_code.present?

      redirect_to merchant_path(@app),
                  alert: "Merchant account must be approved before configuring payment methods."
    end
  end
end
