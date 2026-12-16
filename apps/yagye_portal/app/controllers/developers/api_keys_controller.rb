# frozen_string_literal: true

module Developers
  class ApiKeysController < ApplicationController
    def index
      authorize :developers, :index?

      tab        = params[:tab].presence_in(%w[quickstart api_keys webhooks logs reference]) || "quickstart"
      api_keys   = Developers::ApiKeysQuery.new(policy_scope(PortalApiKey)).call
      webhooks   = Developers::WebhookEndpointsQuery.new(policy_scope(PortalWebhookEndpoint)).call
      pagy       = nil
      deliveries = []
      reveal_key            = flash[:reveal_key]
      reveal_key_id         = flash[:reveal_key_id]
      reveal_webhook_secret = flash[:reveal_webhook_secret]
      spec                  = {}

      if tab == "logs"
        pagy, deliveries = pagy(
          Developers::WebhookDeliveriesQuery.new(policy_scope(PortalWebhookDelivery))
            .call(endpoint_id: params[:endpoint_id], state: params[:state]),
          limit: 25
        )
      elsif tab == "reference"
        spec = CoreApiClient.new.openapi_spec
        if spec.empty?
          cache = Rails.root.join("config/openapi_spec_cache.json")
          spec  = begin
            JSON.parse(File.read(cache))
          rescue JSON::ParserError, Errno::ENOENT
            {}
          end
        end
      end

      sandbox_enabled = if current_user.merchant_user?
        PortalMerchant.find_for(current_user.merchant_code)&.sandbox_enabled? || false
      else
        false
      end

      sandbox_connections = if sandbox_enabled && current_user.merchant_user?
        result = CoreApiClient.new.list_provider_connections(current_user.merchant_code)
        if result.success?
          (result.body["data"] || []).select do |c|
            c["mode"] == "sandbox" && c["status"] == "active" && c["provider_kind"] == "external_psp"
          end
        else
          []
        end
      else
        []
      end

      response.set_header("Cache-Control", "no-store") if reveal_key.present? || reveal_webhook_secret.present?

      render Developers::IndexView.new(
        tab: tab, api_keys: api_keys, webhooks: webhooks,
        deliveries: deliveries, pagy: pagy, reveal_key: reveal_key,
        reveal_key_id: reveal_key_id,
        reveal_webhook_secret: reveal_webhook_secret,
        openapi_spec: spec,
        sandbox_enabled: sandbox_enabled,
        sandbox_connections: sandbox_connections
      )
    end

    def new
      authorize :developers, :manage_keys?
      sandbox = sandbox_allowed?
      live    = live_mode_allowed?
      # Honour an explicit hint from context links (e.g. "Generate one →" in a section).
      # Fall back to best available mode when no hint given.
      suggested = params[:suggested_mode].presence_in(%w[test sandbox live])
      preselect = if suggested == "live" && live
        "live"
      elsif suggested == "sandbox" && sandbox
        "sandbox"
      elsif suggested == "test"
        "test"
      elsif live && current_portal_mode == "live"
        "live"
      elsif sandbox
        "sandbox"
      else
        "test"
      end
      render Developers::KeyFormView.new(
        mode:            preselect,
        sandbox_enabled: sandbox,
        live_enabled:    live
      )
    end

    def create
      authorize :developers, :manage_keys?
      requested_mode = key_params[:mode].presence_in(%w[live sandbox test]) || "test"
      if requested_mode == "live" && !live_mode_allowed?
        redirect_to developers_url(tab: "api_keys"),
                    alert: "Live mode has not been enabled for your account yet."
        return
      end
      if requested_mode == "sandbox" && !sandbox_allowed?
        redirect_to developers_url(tab: "api_keys"),
                    alert: "Sandbox access has not been enabled for your account yet."
        return
      end
      result = CoreApiClient.new.create_api_key(
        merchant_code: current_user.merchant_code,
        label:         key_params[:label],
        mode:          requested_mode,
        kind:          key_params[:kind].presence_in(%w[secret publishable]) || "secret",
        scopes:        Array(key_params[:scopes]),
        created_by:    current_user.user_code
      )
      if result.success?
        audit(action: "api_key.created", resource_type: "api_key",
              outcome: "succeeded", resource_code: result.body["id"],
              metadata: { label: result.body["label"], mode: result.body["mode"] })
        upsert_api_key(result.body)
        flash[:reveal_key] = result.body["key"]
        redirect_to developers_url(tab: "api_keys")
      else
        audit(action: "api_key.created", resource_type: "api_key", outcome: "failed")
        redirect_to developers_url(tab: "api_keys"), alert: result.error_message
      end
    end

    def reveal
      authorize :developers, :manage_keys?
      key = policy_scope(PortalApiKey).find_by!(key_id: params[:key_id])

      result = CoreApiClient.new.reveal_api_key(current_user.merchant_code, key.key_id)
      if result.success?
        raw_key = result.body["key"]
        audit(action: "api_key.revealed", resource_type: "api_key",
              outcome: "succeeded", resource_code: key.key_id,
              metadata: { label: key.label, mode: key.mode })
        flash[:reveal_key] = raw_key
        flash[:reveal_key_id] = key.key_id
        redirect_to developers_url(tab: "api_keys")
      else
        redirect_to developers_url(tab: "api_keys"),
                    alert: result.body["error"]&.dig("message") || "Could not reveal key — it may have been created before reveal support was added. Roll and regenerate it."
      end
    end

    def revoke_modal
      authorize :developers, :manage_keys?
      key = policy_scope(PortalApiKey).find_by!(key_id: params[:key_id])
      render UI::ConfirmModal.new(
        title:          "Revoke API key",
        body:           "\"#{key.label}\" will be permanently revoked. Any integrations using this key will stop working immediately.",
        confirm_path:   developers_key_path(key.key_id),
        confirm_method: "delete",
        confirm_label:  "Revoke key",
        danger:         true
      )
    end

    def destroy
      authorize :developers, :manage_keys?
      key = policy_scope(PortalApiKey).find_by!(key_id: params[:key_id])
      result = CoreApiClient.new.revoke_api_key(
        key.key_id,
        merchant_code: current_user.merchant_code,
        revoked_by:    current_user.user_code
      )
      if result.success?
        audit(action: "api_key.revoked", resource_type: "api_key",
              outcome: "succeeded", resource_code: key.key_id)
        key.update(revoked_at: Time.current)
        redirect_to developers_path(tab: "api_keys"), notice: "API key revoked."
      else
        audit(action: "api_key.revoked", resource_type: "api_key",
              outcome: "failed", resource_code: key.key_id)
        redirect_to developers_path(tab: "api_keys"), alert: result.error_message
      end
    end

    private

    def current_portal_mode
      session[:portal_mode] || "test"
    end

    def live_mode_allowed?
      return false unless current_user.merchant_user?
      PortalMerchant.find_for(current_user.merchant_code)&.live_mode_enabled? || false
    end

    def sandbox_allowed?
      return false unless current_user.merchant_user?
      PortalMerchant.find_for(current_user.merchant_code)&.sandbox_enabled? || false
    end

    def key_params
      params.permit(:label, :mode, :kind, scopes: [])
    end

    def upsert_api_key(body)
      PortalApiKey.upsert(
        {
          key_id:          body["id"],
          merchant_code:   current_user.merchant_code,
          label:           body["label"] || "",
          key_prefix:      body["key_prefix"] || "",
          kind:            body["kind"] || "secret",
          mode:            body["mode"] || "test",
          scopes:          body["scopes"] || [],
          created_by:      body["created_by"],
          last_event_id:   "",
          last_applied_at: Time.current
        },
        unique_by: :key_id,
        update_only: %i[label key_prefix kind mode scopes created_by last_applied_at]
      )
    end
  end
end
