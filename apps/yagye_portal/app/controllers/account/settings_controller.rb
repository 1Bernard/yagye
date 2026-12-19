# frozen_string_literal: true

module Account
  class SettingsController < ApplicationController
    def index
      authorize :settings, :index?
      tab = params[:tab].presence_in(%w[profile security notifications allowlists sso verification payouts checkout receipt]) || "profile"
      merchant_code = current_user.merchant_code
      is_merchant   = current_user.merchant_user?

      audit_events    = current_user.user_audit_events.recent.limit(15)
      tier            = current_user.merchant_tier || 1
      active_sessions = tab == "security" ? current_user.user_sessions.active.order(created_at: :desc).limit(8).to_a : []
      current_session_digest = begin
        raw = session[:user_session_token]
        raw.present? ? Digest::SHA256.hexdigest(raw) : nil
      end

      lists             = tab == "allowlists" ? Settings::AllowlistsQuery.new(merchant_code).call : {}
      ip_allowlists     = lists.fetch(:ip_allowlists,     [])
      ip_blocklists     = lists.fetch(:ip_blocklists,     [])
      msisdn_allowlists = lists.fetch(:msisdn_allowlists, [])
      msisdn_blocklists = lists.fetch(:msisdn_blocklists, [])
      email_blocklists  = lists.fetch(:email_blocklists,  [])

      kyb_application = tab == "verification" && is_merchant ? PortalMerchantApplication.find_by(merchant_code: merchant_code) : nil
      branding        = tab == "verification" && is_merchant ? PortalMerchantBranding.find_or_initialize_for(merchant_code) : nil
      merchant        = tab == "verification" && is_merchant ? PortalMerchant.find_for(merchant_code) : nil

      sso_configs     = tab == "sso" ? SsoConfiguration.order(:name) : []
      psp_connections          = tab == "checkout" && is_merchant ? load_active_psp_connections : []
      checkout_allowed         = nil
      checkout_default_charge  = nil
      if tab == "checkout" && is_merchant
        checkout_config_res     = CoreApiClient.new.get_checkout_config(merchant_code)
        checkout_config_body    = checkout_config_res.success? ? checkout_config_res.body : {}
        checkout_allowed        = Array(checkout_config_body["allowed_methods"]).presence
        checkout_default_charge = checkout_config_body["default_charge_bearer"].presence || "merchant"
        checkout_escrow_enabled         = checkout_config_body["escrow_enabled"] == true
        checkout_escrow_auto_release_days    = checkout_config_body["escrow_auto_release_days"]&.to_i || 7
        checkout_escrow_dispute_window_hours = checkout_config_body["escrow_dispute_window_hours"]&.to_i || 48
      end

      payout_controls, payout_destinations, next_value_date, unsettled_amount, payout_currency =
        tab == "payouts" && is_merchant ? load_payouts_data(merchant_code) : [ {}, [], nil, 0, "GHS" ]

      receipt_settings = tab == "receipt" && is_merchant ? load_receipt_settings(merchant_code) : nil

      render Settings::IndexView.new(
        tab: tab, current_user: current_user,
        ip_allowlists: ip_allowlists, ip_blocklists: ip_blocklists,
        msisdn_allowlists: msisdn_allowlists, msisdn_blocklists: msisdn_blocklists,
        email_blocklists: email_blocklists,
        branding: branding, kyb_application: kyb_application, merchant: merchant,
        audit_events: audit_events, sso_configs: sso_configs, tier: tier,
        active_sessions: active_sessions, current_session_digest: current_session_digest,
        payout_controls: payout_controls, payout_destinations: payout_destinations,
        next_value_date: next_value_date, unsettled_amount: unsettled_amount, payout_currency: payout_currency,
        psp_connections: psp_connections,
        checkout_allowed: checkout_allowed,
        checkout_default_charge: checkout_default_charge,
        checkout_escrow_enabled: checkout_escrow_enabled,
        checkout_escrow_auto_release_days: checkout_escrow_auto_release_days,
        checkout_escrow_dispute_window_hours: checkout_escrow_dispute_window_hours,
        receipt_settings: receipt_settings
      )
    end

    def update_profile
      authorize :settings, :update?
      changing_theme    = params[:theme_preference].present?
      changing_language = params[:language_preference].present?

      if current_user.update(profile_params)
        session[:locale] = current_user.language_preference if changing_language
        unless changing_theme || changing_language
          UserAuditEvents::Record.call(user: current_user, event_type: :profile_updated, request: request)
        end
        notice = if changing_theme    then "Theme updated."
        elsif changing_language then "Language updated."
        else "Profile updated."
        end
        redirect_to settings_path(tab: "profile"), notice: notice
      else
        redirect_to settings_path(tab: "profile"),
                    alert: current_user.errors.full_messages.first || "Could not update profile."
      end
    end

    def receipt_settings
      authorize :settings, :update?
      redirect_to settings_path(tab: "receipt")
    end

    def update_receipt_settings
      authorize :settings, :update?
      return redirect_to settings_path(tab: "receipt"), alert: "Receipt settings are only available to merchants." unless current_user.merchant_user?

      settings = {
        show_fee:        params[:show_fee] == "1",
        show_address:    params[:show_address] == "1",
        show_phone:      params[:show_phone] == "1",
        show_powered_by: params[:show_powered_by] == "1",
        custom_note:     params[:custom_note].to_s.strip.first(500)
      }

      result = CoreApiClient.new.update_receipt_settings(current_user.merchant_code, settings)

      if result.success?
        redirect_to settings_path(tab: "receipt"), notice: "Receipt settings saved."
      else
        redirect_to settings_path(tab: "receipt"), alert: "Could not save receipt settings."
      end
    end

    def update_notifications
      authorize :settings, :update?
      events   = params[:notifications]&.to_unsafe_h || {}
      channels = params[:channels]&.to_unsafe_h || {}

      prefs = {
        "events" => User::NOTIFICATION_EVENT_KEYS.index_with { |k| events[k] == "1" },
        "channels" => User::NOTIFICATION_CHANNEL_KEYS.index_with { |k| channels[k] == "1" }
      }

      current_user.update!(notification_preferences: prefs)
      redirect_to settings_path(tab: "notifications"), notice: "Notification preferences saved."
    end

    def update_password
      authorize :settings, :update?
      has_password = current_user.provider.blank? || current_user.password_set_by_user?
      if has_password && !current_user.valid_password?(params[:current_password])
        return render_password_error("Current password is incorrect.", :current)
      end
      if params[:password].blank?
        return render_password_error("New password cannot be blank.", :current)
      end
      if params[:password] != params[:password_confirmation]
        return render_password_error("Passwords do not match.", :confirmation)
      end
      current_user.update!(password: params[:password], password_set_by_user: true)
      bypass_sign_in(current_user)
      event = has_password ? :password_changed : :password_set
      UserAuditEvents::Record.call(user: current_user, event_type: event, request: request)
      notice = has_password ? "Password updated." : "Password set. You can now sign in with your email and password."
      redirect_to settings_path(tab: "security"), notice: notice
    end

    def update_fee_policy
      authorize :settings, :update?
      return redirect_to settings_path(tab: "checkout"), alert: "Only available to merchants." unless current_user.merchant_user?

      bearer = params[:default_charge_bearer].in?(%w[merchant customer]) ? params[:default_charge_bearer] : "merchant"
      result = CoreApiClient.new.update_checkout_config(current_user.merchant_code, default_charge_bearer: bearer)

      if result.success?
        redirect_to settings_path(tab: "checkout"), notice: "Fee policy updated."
      else
        redirect_to settings_path(tab: "checkout"), alert: "Could not save fee policy."
      end
    end

    def update_escrow_policy
      authorize :settings, :update?
      return redirect_to settings_path(tab: "checkout"), alert: "Only available to merchants." unless current_user.merchant_user?

      enabled       = params[:escrow_enabled] == "1"
      release_days  = params[:escrow_auto_release_days].to_i.clamp(1, 90)
      dispute_hours = params[:escrow_dispute_window_hours].to_i.clamp(1, 720)

      result = CoreApiClient.new.update_checkout_config(
        current_user.merchant_code,
        escrow_enabled: enabled,
        escrow_auto_release_days: release_days,
        escrow_dispute_window_hours: dispute_hours
      )

      if result.success?
        redirect_to settings_path(tab: "checkout"), notice: "Escrow policy updated."
      else
        redirect_to settings_path(tab: "checkout"), alert: "Could not save escrow policy."
      end
    end

    private

    def load_receipt_settings(merchant_code)
      result = CoreApiClient.new.get_receipt_settings(merchant_code)
      result.success? ? result.body : {}
    rescue StandardError
      {}
    end

    def load_active_psp_connections
      result = CoreApiClient.new.list_provider_connections(current_user.merchant_code)
      return [] unless result.success?

      Array(result.body["data"]).select do |c|
        c["provider_kind"] == "external_psp" && c["status"] == "active"
      end
    rescue StandardError
      []
    end

    def load_payouts_data(merchant_code)
      client          = CoreApiClient.new
      controls_result = client.get_settlement_controls(merchant_code)
      controls        = controls_result.success? ? controls_result.body : {}
      dest_result     = client.list_payout_destinations(merchant_code)
      destinations    = dest_result.success? ? (dest_result.body["data"] || []) : []

      codes = destinations.flat_map { |d| [d["added_by"], d["verified_by"]] }.compact.uniq
      user_names = User.where(user_code: codes).each_with_object({}) { |u, h| h[u.user_code] = u.full_name }
      destinations = destinations.map do |d|
        d.merge(
          "added_by_name"    => user_names[d["added_by"]] || d["added_by"],
          "verified_by_name" => user_names[d["verified_by"]] || d["verified_by"]
        )
      end

      pending  = Payouts::PendingSettlementQuery.new(merchant_code).call
      balance = merchant_balance_summary(merchant_code)

      unsettled_amount = balance&.dig(:balance) || 0
      currency         = balance&.dig(:currency) || pending[:currency] || "GHS"

      [ controls, destinations, pending[:next_value_date], unsettled_amount, currency ]
    rescue StandardError
      [ {}, [], nil, 0, "GHS" ]
    end

    def render_password_error(message, field)
      render Settings::IndexView.new(
        tab:                  "security",
        current_user:         current_user,
        audit_events:         current_user.user_audit_events.recent.limit(15),
        password_error:       message,
        password_error_field: field
      ), status: :unprocessable_entity
    end

    def profile_params
      if params[:user]
        params.require(:user).permit(:first_name, :last_name)
      else
        params.permit(:theme_preference, :language_preference)
      end
    end
  end
end
