# frozen_string_literal: true

module Settings
  class IndexView < ApplicationComponent
    include UI::Theme
    include Settings::SidebarConcern

    def initialize(tab: "profile", current_user: nil, roles: [], ip_allowlists: [], ip_blocklists: [],
                   msisdn_allowlists: [], msisdn_blocklists: [], email_blocklists: [], branding: nil,
                   kyb_application: nil, merchant: nil, audit_events: [], sso_configs: [], tier: 1,
                   active_sessions: [], current_session_digest: nil,
                   payout_controls: {}, payout_destinations: [], next_value_date: nil,
                   unsettled_amount: 0, payout_currency: "GHS",
                   psp_connections: [], checkout_allowed: nil, checkout_default_charge: "merchant",
                   checkout_escrow_enabled: false, checkout_escrow_auto_release_days: 7,
                   checkout_escrow_dispute_window_hours: 48,
                   receipt_settings: nil, password_error: nil, password_error_field: nil)
      @tab                    = tab
      @current_user           = current_user
      @roles                  = roles
      @ip_allowlists          = ip_allowlists
      @ip_blocklists          = ip_blocklists
      @msisdn_allowlists      = msisdn_allowlists
      @msisdn_blocklists      = msisdn_blocklists
      @email_blocklists       = email_blocklists
      @branding               = branding
      @kyb_application        = kyb_application
      @merchant               = merchant
      @audit_events           = audit_events
      @sso_configs            = sso_configs
      @tier                   = tier
      @active_sessions        = active_sessions
      @current_session_digest = current_session_digest
      @payout_controls        = payout_controls
      @payout_destinations    = payout_destinations
      @next_value_date        = next_value_date
      @unsettled_amount       = unsettled_amount
      @payout_currency        = payout_currency
      @psp_connections        = psp_connections
      @checkout_allowed       = checkout_allowed
      @checkout_default_charge = checkout_default_charge
      @checkout_escrow_enabled              = checkout_escrow_enabled
      @checkout_escrow_auto_release_days    = checkout_escrow_auto_release_days
      @checkout_escrow_dispute_window_hours = checkout_escrow_dispute_window_hours
      @receipt_settings       = receipt_settings
      @password_error         = password_error
      @password_error_field   = password_error_field
    end

    def view_template
      render Layout::Shell.new(
        active_nav: :settings,
        title:      "Settings",
        breadcrumbs: [
          { label: "Settings", href: settings_path },
          { label: current_tab_label }
        ]
      ) do
        div(class: "flex gap-10 items-start") do
          settings_sidebar
          div(class: "flex-1 min-w-0") do
            case @tab
            when "profile"
              render Settings::ProfilePanel.new(
                current_user: @current_user, roles: @roles,
                audit_events: @audit_events
              )
            when "security"
              render Settings::SecurityPanel.new(current_user: @current_user, audit_events: @audit_events,
                                                 active_sessions: @active_sessions,
                                                 current_session_digest: @current_session_digest,
                                                 password_error: @password_error, password_error_field: @password_error_field)
            when "notifications"
              render Settings::NotificationsPanel.new(current_user: @current_user)
            when "allowlists"
              render Settings::AllowlistsPanel.new(
                ip_allowlists:    @ip_allowlists,
                ip_blocklists:    @ip_blocklists,
                msisdn_allowlists: @msisdn_allowlists,
                msisdn_blocklists: @msisdn_blocklists,
                email_blocklists: @email_blocklists
              )
            when "sso"
              render Settings::SsoSection.new(current_user: @current_user, configs: @sso_configs)
            when "verification"
              render Settings::VerificationPanel.new(
                tier:            @tier,
                branding:        @branding,
                kyb_application: @kyb_application,
                merchant:        @merchant
              )
            when "payouts"
              if @current_user&.merchant_user?
                render Settings::PayoutsPanel.new(
                  controls:         @payout_controls,
                  next_value_date:  @next_value_date,
                  unsettled_amount: @unsettled_amount,
                  currency:         @payout_currency,
                  destinations:     @payout_destinations,
                  current_user:     @current_user,
                  merchant_code:    @current_user.merchant_code
                )
              end
            when "checkout"
              render Settings::CheckoutPanel.new(
                psp_connections: @psp_connections,
                allowed_methods: @checkout_allowed,
                default_charge_bearer: @checkout_default_charge,
                escrow_enabled: @checkout_escrow_enabled,
                escrow_auto_release_days: @checkout_escrow_auto_release_days,
                escrow_dispute_window_hours: @checkout_escrow_dispute_window_hours,
                tier: @tier
              ) if @current_user&.merchant_user?
            when "receipt"
              render Settings::ReceiptPanel.new(settings: @receipt_settings || {}) if @current_user&.merchant_user?
            end
          end
        end
      end
    end

    private

    def settings_active_tab = @tab

    def current_tab_label
      nav_groups.flat_map { |g| g[:items] }.find { |i| i[:key] == @tab }&.dig(:label) || @tab.capitalize
    end
  end
end
