# frozen_string_literal: true

module Layout
  class Sidebar < ApplicationComponent
    include UI::Theme

    register_element :turbo_cable_stream_source

    NAV_SECTIONS = [
      {
        label: nil,
        items: [
          { key: :dashboard, icon: :home,        label: "Dashboard", path: :authenticated_root_path },
          { key: :payments,  icon: :credit_card, label: "Payments",  path: :payments_path },
          { key: :disputes,  icon: :flag,        label: "Disputes",  path: :disputes_path },
          { key: :customers, icon: :users,       label: "Customers", path: :customers_path,
            merchant_only: true }
        ]
      },
      {
        label: "PRODUCTS",
        merchant_only: true,
        items: [
          { key: :payment_links,     icon: :link,   label: "Payment Links",     path: :payment_links_path },
          { key: :invoices,          icon: :file,   label: "Invoices",          path: :invoices_path },
          { key: :checkout_sessions, icon: :wallet, label: "Checkout Sessions", path: :checkout_sessions_path }
        ]
      },
      {
        label: "FINANCE",
        merchant_only: true,
        items: [
          { key: :payouts,            icon: :paper_plane, label: "Payouts",            path: :payouts_path },
          { key: :disbursements,      icon: :arrow_up,    label: "Disbursements",      path: :disbursements_path },
          { key: :settlement_batches, icon: :layers,      label: "Settlement Batches", path: :settlement_batches_path, internal_only: true },
          { key: :reserves,           icon: :lock,        label: "Reserves",           path: :reserves_path, kyb_required: true },
          { key: :analytics,          icon: :trending_up, label: "Analytics",          path: :analytics_fee_statement_path }
        ]
      },
      {
        label: "TEAM",
        items: [
          { key: :team_users,         icon: :users,  label: "Users",         path: :team_users_path },
          { key: :team_role_requests, icon: :clock,  label: "Role Requests", path: :team_role_requests_path,
            internal_only: true }
        ]
      },
      {
        label: "OPERATIONS",
        internal_only: true,
        items: [
          { key: :sales_leads,        icon: :users,          label: "Sales Leads",        path: :ops_leads_path,
            internal_only: true },
          { key: :merchants,          icon: :building,       label: "Merchants",          path: :merchants_path },
          { key: :kyb_reviews,        icon: :shield,         label: "KYB Review",         path: :kyb_reviews_path },
          { key: :approvals,          icon: :check_circle,   label: "Approvals",          path: :compliance_approvals_path },
          { key: :pricing_plans,      icon: :tag,            label: "Pricing Plans",      path: :pricing_plans_path },
          { key: :routing_rules,      icon: :swap,           label: "Routing Rules",      path: :developers_routing_rules_path },
          { key: :reconciliation,     icon: :trending_up,    label: "Reconciliation",     path: :reconciliation_path },
          { key: :bank_statements,    icon: :file,           label: "Bank Statements",    path: :payments_bank_statements_path },
          { key: :settlements,        icon: :wallet,         label: "Settlements",        path: :settlements_path },
          { key: :webhook_activity,   icon: :refresh,        label: "Webhook Activity",   path: :developers_deliveries_path,
            internal_only: true },
          { key: :risk,               icon: :alert_triangle, label: "Risk & Fraud",       path: :risk_flagged_payments_path,
            internal_only: true }
        ]
      },
      {
        label: "DEVELOPERS",
        merchant_only: true,
        items: [
          { key: :developers,       icon: :hash,   label: "Developers",   path: :developers_path },
          { key: :psp_providers,    icon: :layers, label: "PSP Providers", path: :developers_providers_path, sandbox_or_kyb_required: true },
          { key: :merchant_routing, icon: :swap,   label: "My Routing",    path: :developers_merchant_routing_index_path, kyb_required: true }
        ]
      },
      {
        label: "ACCOUNT",
        items: [
          { key: :activity,         icon: :clock,   label: "Activity",       path: :activity_path },
          { key: :settings_pricing, icon: :tag,     label: "Pricing & Fees", path: :settings_pricing_path,
            merchant_only: true }
        ]
      }
    ].freeze

    def initialize(active:, kyb_approved: false)
      @active       = active
      @kyb_approved = kyb_approved
    end

    def view_template
      # Ops-only Turbo Stream subscription for the real-time risk badge.
      # Broadcasts arrive on "risk_ops_global" when payment.risk_flagged events are consumed.
      if internal_staff?
        signed = Turbo::StreamsChannel.signed_stream_name("risk_ops_global")
        turbo_cable_stream_source(
          channel: "Turbo::StreamsChannel",
          signed_stream_name: signed
        )
      end

      # Width is managed by .sidebar-wrapper CSS (240px) and .sidebar-collapsed (64px).
      # h-full fills the h-screen overflow-hidden parent set in Shell.
      nav(class: "sidebar-wrapper bg-white border-r border-gray-100 flex flex-col h-full flex-shrink-0",
          data: { controller: "sidebar" }) do
        logo_block
        div(class: "flex-1 overflow-y-auto overflow-x-hidden") do
          div(class: "py-4") do
            NAV_SECTIONS.each { |s| nav_section(s) }
          end
        end
        sidebar_console_btn
        sidebar_footer_dock
      end
    end

    private

    # ── Logo block: exactly 56px to align border-bottom with topbar ────────────

    def logo_block
      # sidebar-logo-block lets CSS adjust padding in collapsed mode
      div(class: "sidebar-logo-block",
          style: "display:flex;align-items:center;justify-content:space-between;" \
                 "height:56px;border-bottom:1px solid #{BORDER};flex-shrink:0;overflow:hidden") do
        # Full text logo — visible when expanded, hidden when collapsed
        img(src: asset_path("yagye-text.png"),
            alt: "Yagye",
            class: "sidebar-logo-full",
            style: "height:26px;width:auto;object-fit:contain;flex-shrink:0")

        # Icon-only logo — hidden when expanded, visible when collapsed
        img(src: asset_path("yagye.png"),
            alt: "Yagye",
            class: "sidebar-logo-icon",
            style: "width:28px;height:28px;object-fit:contain;flex-shrink:0")

        # Collapse toggle — left chevron = collapse, right = expand
        button(type: "button",
               class: "sidebar-collapse-btn topbar-icon-btn",
               style: "display:flex;align-items:center;justify-content:center;width:26px;height:26px;" \
                      "border-radius:7px;flex-shrink:0;color:#{SUBTLE_TEXT}",
               data:  { action: "click->sidebar#toggle" },
               title: "Toggle sidebar") do
          span(class: "sidebar-collapse-icon",
               style: "display:flex;width:14px;height:14px") do
            render UI::Icon.new(:chev, class: "w-full h-full")
          end
        end
      end
    end

    # ── Nav sections ────────────────────────────────────────────────────────────

    def nav_section(section)
      return if section[:internal_only] && !internal_staff?
      return if section[:merchant_only] && internal_staff?

      div(class: "px-3 mb-1") do
        if section[:label]
          p(class: "sidebar-section-label #{SIDEBAR_LABEL}") { plain section[:label] }
        end
        section[:items].each { |item| nav_item(item) }
      end
    end

    def nav_item(item)
      return if item[:internal_only] && !internal_staff?
      return if item[:merchant_only] && internal_staff?
      return if item[:live_only] && Current.mode != "live"

      locked = if item[:sandbox_or_kyb_required]
        !@kyb_approved && !portal_sandbox_enabled?
      else
        item[:kyb_required] && !@kyb_approved
      end

      if locked
        locked_nav_item(item)
      else
        active    = @active == item[:key]
        path_key  = internal_staff? && item[:staff_path] ? item[:staff_path] : item[:path]
        path      = begin
                      send(path_key)
                    rescue NameError, NoMethodError
                      "#"
                    end
        base   = active ? NAV_ITEM_ON : NAV_ITEM
        cls    = "#{base} sidebar-nav-item"

        a(href: path, class: cls, data: { nav_tooltip: item[:label] }) do
          span(class: active ? NAV_ICON_ON : "#{NAV_ICON_OFF} flex-shrink-0") do
            render UI::Icon.new(item[:icon], class: ICON_NAV)
          end
          span(class: "sidebar-nav-label") { item[:label] }
          risk_nav_badge  if item[:key] == :risk
          notif_nav_badge if item[:key] == :notifications
        end
      end
    end

    def locked_nav_item(item)
      path = begin
               send(item[:path])
             rescue NameError, NoMethodError
               "#"
             end
      cls = "#{NAV_ITEM} sidebar-nav-item opacity-50"

      a(href: path, class: cls,
        data: { nav_tooltip: "#{item[:label]} — complete KYB to unlock" }) do
        span(class: "#{NAV_ICON_OFF} flex-shrink-0") do
          render UI::Icon.new(item[:icon], class: ICON_NAV)
        end
        span(class: "sidebar-nav-label") { item[:label] }
        span(class: "sidebar-nav-label ml-auto flex-shrink-0",
             style: "display:flex;width:12px;height:12px;opacity:0.6") do
          render UI::Icon.new(:lock, class: "w-full h-full")
        end
      end
    end

    def notif_nav_badge
      return unless current_user
      count = PortalNotification.for_user(current_user).unread.count
      style = "display:inline-flex;align-items:center;justify-content:center;min-width:16px;" \
              "height:16px;border-radius:8px;background:#3b82f6;color:#fff;font-size:9px;" \
              "font-weight:700;padding:0 4px;margin-left:4px;flex-shrink:0;"
      if count.positive?
        span(id: "notif-sidebar-badge", class: "sidebar-nav-label", style: style) do
          plain count > 99 ? "99+" : count.to_s
        end
      else
        span(id: "notif-sidebar-badge", style: "display:none;")
      end
    rescue StandardError
      span(id: "notif-sidebar-badge", style: "display:none;")
    end

    def risk_nav_badge
      count = Payment.where(risk_decision: "review").count
      style = "display:inline-flex;align-items:center;justify-content:center;min-width:16px;" \
              "height:16px;border-radius:8px;background:#ef4444;color:#fff;font-size:9px;" \
              "font-weight:700;padding:0 4px;margin-left:4px;flex-shrink:0;"
      if count.positive?
        span(id: "risk-nav-badge", class: "sidebar-nav-label", style: style) { plain count.to_s }
      else
        span(id: "risk-nav-badge", style: "display:none;")
      end
    rescue StandardError
      span(id: "risk-nav-badge", style: "display:none;")
    end

    # ── Identity dock (bottom) ─────────────────────────────────────────────────
    # Unified profile + environment area. Collapsed: avatar + mode pip.
    # Expanded: trigger button opens upward dropdown with identity, mode,
    # tier/KYB status, settings, and sign out.

    def sidebar_console_btn
      path   = internal_staff? ? "/ai/ops-chat" : "/ai/chat"
      active = @active == :ai_chat
      bg     = active ? "rgba(61,71,245,0.1)" : "transparent"
      txt    = active ? "#3D47F5"             : BODY_TEXT
      ico    = active ? "#3D47F5"             : SUBTLE_TEXT

      div(style: "padding:8px 12px 6px;border-top:1px solid #{BORDER};flex-shrink:0") do
        a(href: path,
          class: "sidebar-nav-item flex items-center gap-3 w-full px-2.5 py-2 rounded-xl " \
                 "text-[13.5px] font-medium transition-all no-underline",
          style: "background:#{bg};color:#{txt}",
          data:  { nav_tooltip: "Console" }) do
          span(class: "flex-shrink-0",
               style: "display:flex;width:16px;height:16px;color:#{ico}") do
            render UI::Icon.new(:sparkles, class: "w-full h-full")
          end
          span(class: "sidebar-nav-label") { plain "Console" }
        end
      end
    end

    def sidebar_footer_dock
      if Current.user&.merchant_user?
        identity_dock_merchant
      elsif internal_staff?
        identity_dock_staff
      end
    rescue StandardError
      nil
    end

    # ── Merchant identity dock ─────────────────────────────────────────────────

    def identity_dock_merchant
      user     = Current.user
      live     = Current.mode == "live"
      enabled  = live_mode_enabled?
      tier     = begin; user.merchant_tier; rescue NoMethodError; 1; end
      initials = dock_initials(user)
      dot_bg   = live ? "#16a34a" : "#d97706"
      dot_glow = live ? "rgba(22,163,74,0.2)" : "rgba(217,119,6,0.2)"

      div(style: "padding:10px 12px 12px;border-top:1px solid #{BORDER};flex-shrink:0") do
        # Collapsed: avatar + mode pip links to settings
        div(class: "sidebar-dock-collapsed",
            style: "align-items:center;justify-content:center;padding:4px 0") do
          a(href: settings_path, style: "position:relative;display:inline-flex",
            title: "#{user.full_name} · #{live ? 'Live' : 'Test'} mode") do
            render UI::Avatar.new(initials, size: :sm)
            mode_pip(dot_bg, dot_glow)
          end
        end

        # Expanded: identity button + upward dropdown
        div(class: "sidebar-tier-card", data: { controller: "dropdown" },
            style: "position:relative") do
          dock_trigger_btn(user, initials, (live ? "Live mode" : "Test mode"), dot_bg, dot_glow)

          div(class: "left-0 right-0 bottom-full mb-2 #{DROPDOWN_MENU}",
              style: "padding:5px;width:216px",
              data: { dropdown_target: "menu" }) do
            dock_identity_header(user)
            div(class: DROPDOWN_SEP)
            merchant_mode_rows(live, enabled)
            merchant_tier_row(tier)
            div(class: DROPDOWN_SEP)
            dock_settings_link
            dock_sign_out_link
          end
        end
      end
    end

    # ── Staff identity dock ────────────────────────────────────────────────────

    def identity_dock_staff
      user     = Current.user
      initials = dock_initials(user)

      div(style: "padding:10px 12px 12px;border-top:1px solid #{BORDER};flex-shrink:0") do
        div(class: "sidebar-dock-collapsed",
            style: "align-items:center;justify-content:center;padding:4px 0") do
          a(href: settings_path, style: "position:relative;display:inline-flex",
            title: user.full_name) do
            render UI::Avatar.new(initials, size: :sm)
            mode_pip(BRAND, "rgba(61,71,245,0.2)")
          end
        end

        div(class: "sidebar-tier-card", data: { controller: "dropdown" },
            style: "position:relative") do
          dock_trigger_btn(user, initials, "Staff", BRAND, "rgba(61,71,245,0.2)")

          div(class: "left-0 right-0 bottom-full mb-2 #{DROPDOWN_MENU}",
              style: "padding:5px;width:216px",
              data: { dropdown_target: "menu" }) do
            dock_identity_header(user)
            div(class: DROPDOWN_SEP)
            dock_settings_link
            dock_sign_out_link
          end
        end
      end
    end

    # ── Shared dock primitives ─────────────────────────────────────────────────

    def dock_trigger_btn(user, initials, sublabel, dot_bg, dot_glow)
      button(type: "button",
             style: "width:100%;display:flex;align-items:center;gap:9px;padding:9px 10px;" \
                    "background:#{SURFACE};border:1px solid #{BORDER};border-radius:10px;" \
                    "cursor:pointer;text-align:left",
             data: { action: "click->dropdown#toggle" }) do
        div(style: "position:relative;flex-shrink:0") do
          render UI::Avatar.new(initials, size: :sm)
          mode_pip(dot_bg, dot_glow)
        end
        div(style: "flex:1;min-width:0") do
          p(style: "font-size:12.5px;font-weight:600;color:#{INK};line-height:1.2;margin:0;" \
                   "overflow:hidden;text-overflow:ellipsis;white-space:nowrap") do
            plain user.full_name
          end
          p(style: "font-size:10.5px;font-weight:500;color:#{MUTED_TEXT};line-height:1.2;margin:0") do
            plain sublabel
          end
        end
        span(style: "display:flex;width:11px;height:11px;color:#{SUBTLE_TEXT};flex-shrink:0;" \
                    "transform:rotate(180deg)") do
          render UI::Icon.new(:chev, class: "w-full h-full")
        end
      end
    end

    def mode_pip(color, glow)
      span(style: "position:absolute;bottom:-1px;right:-1px;width:8px;height:8px;" \
                  "border-radius:50%;background:#{color};border:1.5px solid white;" \
                  "box-shadow:0 0 0 2px #{glow}")
    end

    def dock_identity_header(user)
      merchant_name = begin
        user.merchant_user? ? PortalMerchant.find_for(user.merchant_code)&.name : nil
      rescue StandardError
        nil
      end

      div(style: "padding:10px 10px 8px;display:flex;align-items:center;gap:9px") do
        render UI::Avatar.new(dock_initials(user), size: :md)
        div(style: "min-width:0;flex:1") do
          p(style: "font-size:12.5px;font-weight:600;color:#{INK};line-height:1.3;margin:0;" \
                   "overflow:hidden;text-overflow:ellipsis;white-space:nowrap") do
            plain user.full_name
          end
          p(style: "font-size:11px;font-weight:500;color:#{MUTED_TEXT};line-height:1.3;margin:0") do
            plain dock_role_label(user)
          end
          if merchant_name.present?
            p(style: "font-size:11px;color:#{SUBTLE_TEXT};line-height:1.3;margin:0;" \
                     "overflow:hidden;text-overflow:ellipsis;white-space:nowrap") do
              plain merchant_name
            end
          end
        end
      end
    end

    def merchant_mode_rows(live, enabled)
      dot_bg   = live ? "#16a34a" : "#d97706"
      dot_glow = live ? "rgba(22,163,74,0.16)" : "rgba(217,119,6,0.16)"
      label    = live ? "Live mode" : "Test mode"
      env_sub  = live ? "Production rail" : (portal_sandbox_enabled? ? "Sandbox rail" : "Simulation rail")

      div(style: "padding:2px 0") do
        div(style: "display:flex;align-items:center;gap:8px;padding:7px 10px") do
          span(style: "width:7px;height:7px;border-radius:50%;background:#{dot_bg};flex-shrink:0;" \
                      "box-shadow:0 0 0 2.5px #{dot_glow}")
          div(style: "flex:1;min-width:0") do
            p(style: "font-size:12px;font-weight:600;color:#{INK};margin:0;line-height:1.2") { plain label }
            p(style: "font-size:10.5px;color:#{MUTED_TEXT};margin:0;line-height:1.2") { plain env_sub }
          end

          if !live && !enabled
            a(href: settings_path(tab: "verification"),
              style: "font-size:11px;font-weight:700;color:#{BRAND};white-space:nowrap;text-decoration:none") do
              plain "Go live →"
            end
          else
            target = live ? "test" : "live"
            hint   = live ? "Switch to test" : "Switch to live"
            form(action: portal_mode_path, method: :post, data: { turbo: false },
                 style: "flex-shrink:0") do
              input(type: "hidden", name: "_method",            value: "post")
              input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
              input(type: "hidden", name: "mode",               value: target)
              button(type: "submit",
                     style: "font-size:11px;font-weight:600;color:#{MUTED_TEXT};background:none;" \
                            "border:none;cursor:pointer;padding:0;white-space:nowrap") do
                plain hint
              end
            end
          end
        end
      end
    end

    def merchant_tier_row(tier)
      return unless tier

      tier_color = case tier
                   when 3 then "#16a34a"
                   when 2 then "#3D47F5"
                   else        "#6b7280"
                   end
      tier_label = tier == 3 ? "Verified" : (tier == 2 ? "KYB in review" : "KYB required")

      if tier < 3
        a(href: settings_path(tab: "verification"),
          class: "sidebar-dock-row",
          style: "display:flex;align-items:center;gap:7px;padding:6px 10px;text-decoration:none") do
          tier_badge_span(tier, tier_color)
          span(style: "font-size:11.5px;color:#{MUTED_TEXT};flex:1") { plain tier_label }
          span(style: "display:flex;width:11px;height:11px;color:#{SUBTLE_TEXT};flex-shrink:0") do
            render UI::Icon.new(:chev_right, class: "w-full h-full")
          end
        end
      else
        div(style: "display:flex;align-items:center;gap:7px;padding:6px 10px") do
          tier_badge_span(tier, tier_color)
          span(style: "font-size:11.5px;color:#{MUTED_TEXT};flex:1") { plain tier_label }
        end
      end
    end

    def tier_badge_span(tier, color)
      span(style: "font-size:9.5px;font-weight:700;padding:2px 5px;border-radius:4px;" \
                  "background:#{CARD_BG};border:1px solid #{BORDER_MED};color:#{color};flex-shrink:0") do
        plain "Tier #{tier}"
      end
    end

    def dock_settings_link
      a(href: settings_path, class: "topbar-menu-item") do
        span(style: "display:flex;width:14px;height:14px;color:#{SUBTLE_TEXT}") do
          render UI::Icon.new(:settings, class: "w-full h-full")
        end
        plain "Settings"
      end
    end

    def dock_sign_out_link
      a(href: destroy_user_session_path,
        data: { turbo_method: :delete },
        class: "topbar-menu-item topbar-menu-item--danger") do
        span(style: "display:flex;width:14px;height:14px") do
          render UI::Icon.new(:logout, class: "w-full h-full")
        end
        plain "Sign out"
      end
    end

    def dock_initials(user)
      user.full_name.split.map { |w| w[0] }.first(2).join.upcase
    end

    def dock_role_label(user)
      return "Yagye Staff" if user.internal_staff?
      user.roles.first&.name&.tr("_", " ")&.split&.map(&:capitalize)&.join(" ") || "Merchant"
    rescue StandardError
      "Merchant"
    end

    def live_mode_enabled?
      return false unless Current.user&.merchant_user?
      PortalMerchant.find_for(Current.user.merchant_code)&.live_mode_enabled? || false
    rescue StandardError
      false
    end

    def portal_sandbox_enabled?
      return false unless Current.user&.merchant_user?
      PortalMerchant.find_for(Current.user.merchant_code)&.sandbox_enabled? || false
    rescue StandardError
      false
    end

    def internal_staff?
      Current.user&.internal_staff?
    rescue StandardError
      false
    end
  end
end
