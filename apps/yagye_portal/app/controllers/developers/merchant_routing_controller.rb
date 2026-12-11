# frozen_string_literal: true

module Developers
  class MerchantRoutingController < ApplicationController
    before_action :require_approved_merchant!
    skip_before_action :require_approved_merchant!, only: :index
    before_action :require_live_mode!, except: :index

    def index
      authorize :developers, :manage_merchant_routing?
      if Current.mode == "live" && kyb_locked?
        return render Developers::MerchantRoutingIndexView.new(configurations: [], kyb_locked: true,
                                                               kyb_submitted: kyb_submitted?)
      end
      if live_locked?
        return render Developers::MerchantRoutingIndexView.new(configurations: [], live_locked: true,
                                                               live_enabled: merchant_live_mode_enabled?)
      end
      result = core.list_routing_configurations(
        scope: "merchant",
        merchant_code: current_user.merchant_code
      )
      @configurations = result.success? ? (result.body["data"] || []) : []
      render Developers::MerchantRoutingIndexView.new(configurations: @configurations, kyb_locked: false)
    end

    def new
      authorize :developers, :manage_merchant_routing?
      conn_result = core.list_provider_connections(current_user.merchant_code)
      providers = build_provider_list(conn_result)
      render Developers::MerchantRoutingGraphView.new(
        configuration: nil,
        providers: providers,
        mode: :new
      )
    end

    def edit
      authorize :developers, :manage_merchant_routing?
      config_result = core.get_routing_configuration(params[:id])
      conn_result   = core.list_provider_connections(current_user.merchant_code)

      unless config_result.success?
        return redirect_to developers_merchant_routing_index_path, alert: "Configuration not found."
      end

      providers = build_provider_list(conn_result)
      render Developers::MerchantRoutingGraphView.new(
        configuration: config_result.body,
        providers: providers,
        mode: :edit
      )
    end

    def create
      authorize :developers, :manage_merchant_routing?
      conn_result = core.list_provider_connections(current_user.merchant_code)
      merchant_id = conn_result.success? ? conn_result.body["merchant_id"] : nil
      payload     = JSON.parse(params[:graph_payload] || "{}")

      result = core.create_routing_configuration(
        name:          params[:name].presence || "My routing",
        scope:         "merchant",
        merchant_id:   merchant_id,
        description:   params[:description],
        graph_payload: payload
      )

      if result.success?
        audit(action: "merchant_routing.created", resource_type: "routing_configuration",
              outcome: "succeeded", resource_code: result.body["id"],
              metadata: { name: params[:name] })
        redirect_to edit_developers_merchant_routing_path(result.body["id"]),
                    notice: "Configuration saved as draft."
      else
        audit(action: "merchant_routing.created", resource_type: "routing_configuration",
              outcome: "failed", metadata: { name: params[:name] })
        redirect_to new_developers_merchant_routing_path, alert: result.error_message
      end
    rescue JSON::ParserError
      redirect_to new_developers_merchant_routing_path, alert: "Invalid graph payload — please try again."
    end

    def update
      authorize :developers, :manage_merchant_routing?
      payload = JSON.parse(params[:graph_payload] || "{}")
      result  = core.update_routing_configuration(
        params[:id],
        name:          params[:name].presence || "My routing",
        description:   params[:description],
        graph_payload: payload
      )

      if result.success?
        audit(action: "merchant_routing.updated", resource_type: "routing_configuration",
              outcome: "succeeded", resource_code: params[:id])
        redirect_to edit_developers_merchant_routing_path(params[:id]),
                    notice: "Configuration updated."
      else
        redirect_to edit_developers_merchant_routing_path(params[:id]),
                    alert: result.error_message
      end
    rescue JSON::ParserError
      redirect_to edit_developers_merchant_routing_path(params[:id]),
                  alert: "Invalid graph payload — please try again."
    end

    def publish
      authorize :developers, :manage_merchant_routing?
      result = core.activate_routing_configuration(params[:id])

      if result.success?
        audit(action: "merchant_routing.published", resource_type: "routing_configuration",
              outcome: "succeeded", resource_code: params[:id])
        redirect_to developers_merchant_routing_index_path,
                    notice: "Configuration published and active."
      else
        audit(action: "merchant_routing.published", resource_type: "routing_configuration",
              outcome: "failed", resource_code: params[:id])
        redirect_to edit_developers_merchant_routing_path(params[:id]),
                    alert: result.error_message
      end
    end

    private

    # Native MNO rails are owned by Yagye and managed via the ops routing graph.
    # Exposing them here would let a merchant's routing config silently switch a
    # transaction from Model B (merchant's own PSP) to Model A (Yagye's rail),
    # breaking the settlement chain and fee model.
    NATIVE_RAIL_CODES = %w[mtn_momo mtn_momo_gh telecel_cash telecel_cash_gh airteltigo airteltigo_money_gh simulator].freeze

    # Known method capabilities per provider code. Unlisted providers get all methods.
    PSP_METHODS = {
      "stripe"           => %w[card],
      "paystack"         => %w[mobile_money card],
      "paystack_gh"      => %w[mobile_money card],
      "flutterwave"      => %w[mobile_money card bank_transfer],
      "flutterwave_gh"   => %w[mobile_money card bank_transfer]
    }.freeze

    def build_provider_list(conn_result)
      return [] unless conn_result.success?

      (conn_result.body["data"] || [])
        .select { |c| c["status"] == "active" && NATIVE_RAIL_CODES.exclude?(c["provider_code"].to_s) }
        .map do |c|
          {
            code:    c["provider_code"],
            label:   c["provider_name"] || c["provider_code"].to_s.titleize,
            color:   psp_color(c["provider_code"]),
            kind:    "external_psp",
            methods: PSP_METHODS.fetch(c["provider_code"].to_s, %w[mobile_money card bank_transfer])
          }
        end
    end

    def psp_color(code)
      {
        "paystack"     => "#00C3F7",
        "paystack_gh"  => "#00C3F7",
        "flutterwave"  => "#F5A623",
        "flutterwave_gh" => "#F5A623"
      }.fetch(code.to_s, "#6b7280")
    end

    def kyb_locked?
      !current_user.internal_staff? && (current_user.merchant_tier || 0) < 3
    end

    def kyb_submitted?
      !current_user.internal_staff? && (current_user.merchant_tier || 0) >= 2
    end

    def live_locked?
      current_user.merchant_user? && Current.mode != "live"
    end

    def merchant_live_mode_enabled?
      return false unless current_user.merchant_user?
      PortalMerchant.find_for(current_user.merchant_code)&.live_mode_enabled? || false
    end

    def require_live_mode!
      return if current_user.internal_staff?
      unless Current.mode == "live"
        redirect_to developers_merchant_routing_index_path, alert: "Routing management is only available in Live mode."
      end
    end

    def require_approved_merchant!
      return if current_user.internal_staff?
      unless (current_user.merchant_tier || 0) >= 3
        redirect_to developers_path,
          alert: "Routing customization requires an approved account."
      end
    end

    def core = CoreApiClient.new
  end
end
