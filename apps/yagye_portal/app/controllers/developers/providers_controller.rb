# frozen_string_literal: true

module Developers
  class ProvidersController < ApplicationController
    before_action :require_approved_merchant!
    skip_before_action :require_approved_merchant!, only: :index
    before_action :require_psp_access!, except: :index

    SUPPORTED_PSPS = [
      { code: "paystack",    label: "Paystack",    color: "#00C3F7", methods: %w[card mobile_money] },
      { code: "flutterwave", label: "Flutterwave", color: "#F5A623", methods: %w[card mobile_money] },
      { code: "stripe",      label: "Stripe",      color: "#635BFF", methods: %w[card] }
    ].freeze

    def index
      authorize :developers, :manage_psp_connections?
      if Current.mode == "live" && kyb_locked?
        return render Developers::ProvidersIndexView.new(connections: [], psps: SUPPORTED_PSPS,
                                                         kyb_locked: true, kyb_submitted: kyb_submitted?)
      end
      if access_locked?
        return render Developers::ProvidersIndexView.new(connections: [], psps: SUPPORTED_PSPS,
                                                         access_locked: true)
      end
      result = core.list_provider_connections(current_user.merchant_code)
      all = result.success? ? (result.body["data"] || []) : []
      connections = all.select { |c| c["provider_kind"] == "external_psp" }
      connections = connections.select { |c| c["mode"] == "sandbox" } unless Current.mode == "live"

      cc_result        = core.get_checkout_config(current_user.merchant_code)
      checkout_allowed = cc_result.success? ? Array(cc_result.body["allowed_methods"]).presence : nil
      checkout_allowed ||= %w[mobile_money card bank_transfer]

      render Developers::ProvidersIndexView.new(connections: connections, psps: SUPPORTED_PSPS,
                                                kyb_locked: false, sandbox_mode: Current.mode != "live",
                                                checkout_allowed: checkout_allowed)
    end

    def new
      authorize :developers, :manage_psp_connections?
      render Developers::ProviderFormView.new(connection: nil, psps: SUPPORTED_PSPS, mode: :new,
                                              error: nil, sandbox_only: Current.mode != "live")
    end

    def create
      authorize :developers, :manage_psp_connections?
      if Current.mode != "live" && params[:mode] == "live"
        return redirect_to developers_providers_path,
                           alert: "Live connections can only be added in Live mode."
      end
      attrs = {
        provider_code:   params[:provider_code],
        mode:            params[:mode].presence || "sandbox",
        priority:        params[:priority].to_i.clamp(1, 99),
        enabled_methods: Array(params[:enabled_methods]).reject(&:empty?),
        api_key:         params[:api_key],
        secret_key:      params[:secret_key],
        base_url:        params[:base_url].presence
      }.compact

      result = core.create_provider_connection(current_user.merchant_code, attrs)

      if result.success?
        audit(action: "provider_connection.created", resource_type: "merchant_provider_connection",
              outcome: "succeeded", metadata: { provider_code: attrs[:provider_code], mode: attrs[:mode] })
        redirect_to developers_providers_path, notice: "#{psp_label(attrs[:provider_code])} connected successfully."
      else
        audit(action: "provider_connection.created", resource_type: "merchant_provider_connection",
              outcome: "failed", metadata: { provider_code: attrs[:provider_code] })
        render Developers::ProviderFormView.new(connection: nil, psps: SUPPORTED_PSPS, mode: :new,
                                                error: result.error_message,
                                                sandbox_only: Current.mode != "live"),
               status: :unprocessable_entity
      end
    end

    def edit
      authorize :developers, :manage_psp_connections?
      result = core.list_provider_connections(current_user.merchant_code)
      connections = result.success? ? (result.body["data"] || []) : []
      connection = connections.find { |c| c["id"] == params[:id] }
      render Developers::ProviderFormView.new(connection: connection, psps: SUPPORTED_PSPS, mode: :edit,
                                              error: nil, sandbox_only: Current.mode != "live")
    end

    def update
      authorize :developers, :manage_psp_connections?
      attrs = {
        priority:        params[:priority].to_i.clamp(1, 99),
        status:          params[:status].presence,
        enabled_methods: Array(params[:enabled_methods]).reject(&:empty?),
        api_key:         params[:api_key].presence,
        secret_key:      params[:secret_key].presence,
        base_url:        params[:base_url].presence
      }.compact

      result = core.update_provider_connection(params[:id], attrs)

      if result.success?
        redirect_to developers_providers_path, notice: "Provider updated."
      else
        redirect_to developers_providers_path, alert: result.error_message
      end
    end

    def deactivate_modal
      authorize :developers, :manage_psp_connections?
      result = core.list_provider_connections(current_user.merchant_code)
      connections = result.success? ? (result.body["data"] || []) : []
      connection  = connections.find { |c| c["id"] == params[:id] }
      label = connection ? (SUPPORTED_PSPS.find { |p| p[:code] == connection["provider_code"] }&.dig(:label) || connection["provider_code"].to_s.titleize) : "this provider"
      render UI::ConfirmModal.new(
        title:          "Disable #{label}?",
        body:           "Payments will immediately stop routing through #{label}. You can re-enable it at any time.",
        confirm_path:   deactivate_developers_provider_path(params[:id]),
        confirm_method: "post",
        confirm_label:  "Disable",
        danger:         true
      )
    end

    def deactivate
      authorize :developers, :manage_psp_connections?
      result = core.deactivate_provider_connection(params[:id])

      if result.success?
        audit(action: "provider_connection.deactivated", resource_type: "merchant_provider_connection",
              outcome: "succeeded", resource_code: params[:id])
        redirect_to developers_providers_path, notice: "Provider disabled."
      else
        redirect_to developers_providers_path, alert: result.error_message
      end
    end

    private

    def kyb_locked?
      !current_user.internal_staff? && (current_user.merchant_tier || 0) < 3
    end

    def kyb_submitted?
      !current_user.internal_staff? && (current_user.merchant_tier || 0) >= 2
    end

    def access_locked?
      current_user.merchant_user? && Current.mode != "live" && !sandbox_enabled?
    end

    def sandbox_enabled?
      return false unless current_user.merchant_user?
      PortalMerchant.find_for(current_user.merchant_code)&.sandbox_enabled? || false
    end

    def require_psp_access!
      return if current_user.internal_staff?
      return if Current.mode == "live"
      unless sandbox_enabled?
        redirect_to developers_providers_path,
                    alert: "PSP management requires sandbox access or Live mode."
      end
    end

    def require_approved_merchant!
      return if current_user.internal_staff?
      return if sandbox_enabled?
      unless (current_user.merchant_tier || 0) >= 3
        redirect_to developers_path,
          alert: "PSP management requires an approved account."
      end
    end

    def psp_label(code)
      SUPPORTED_PSPS.find { |p| p[:code] == code }&.dig(:label) || code.to_s.titleize
    end

    def core = CoreApiClient.new
  end
end
