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
          { key: :team_users,         icon: :users,  label: "Users",               path: :team_users_path },
          { key: :team_role_requests, icon: :clock,  label: "Role Requests",       path: :team_role_requests_path,
            internal_only: true },
          { key: :team_roles,         icon: :shield, label: "Roles & Permissions", path: :team_roles_path }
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
          { key: :activity,         icon: :clock,    label: "Activity",       path: :activity_path },
          { key: :settings,         icon: :settings, label: "Settings",       path: :settings_path },
          { key: :settings_pricing, icon: :tag,      label: "Pricing & Fees", path: :settings_pricing_path,
            merchant_only: true },
          { key: :help,             icon: :headset,  label: "Help & Support", path: :help_path }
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

    # ── Sidebar footer dock (unified Environment + Tier status dock) ────────────

    def sidebar_footer_dock
      if show_merchant_dock?
        merchant_status_dock
      elsif internal_staff?
        staff_status_dock
      end
    end

    def show_merchant_dock?
      Current.user&.merchant_user?
    rescue StandardError
      false
    end

    def merchant_status_dock
      user    = Current.user
      tier    = begin
                  user.merchant_tier
                rescue NoMethodError
                  1
                end
      live    = Current.mode == "live"
      enabled = live_mode_enabled?
      dot     = live ? "#16a34a" : "#d97706"

      div(style: "padding:10px 12px 12px;border-top:1px solid #{BORDER};flex-shrink:0") do
        # Collapsed-only status dot
        div(class: "sidebar-dock-collapsed",
            style: "align-items:center;justify-content:center;padding:6px 0",
            title: "#{live ? 'Live mode' : 'Test mode'} · Tier #{tier}") do
          span(style: "width:8px;height:8px;border-radius:50%;background:#{dot};" \
                      "box-shadow:0 0 0 3px #{live ? 'rgba(22,163,74,0.16)' : 'rgba(217,119,6,0.16)'}")
        end

        # Expanded unified card
        div(class: "sidebar-tier-card",
            style: "border-radius:12px;border:1px solid #{BORDER};background:#{SURFACE};overflow:hidden") do
          # Row 1: Environment toggle / status
          if !live && !enabled
            dock_mode_locked_row
          else
            dock_mode_active_row(live)
          end

          # Hairline divider
          div(style: "height:1px;background:#{BORDER}")

          # Row 2: Tier & limit / upgrade link
          dock_tier_row(tier)
        end
      end
    end

    def dock_mode_active_row(live)
      label   = live ? "Live mode" : "Test mode"
      env_sub = live ? "Production rail" : (portal_sandbox_enabled? ? "Sandbox rail" : "Simulation rail")
      target  = live ? "test" : "live"
      dot     = live ? "#16a34a" : "#d97706"
      hint    = live ? "Switch to test" : "Switch to live"

      form(action: portal_mode_path, method: :post, data: { turbo: false }) do
        input(type: "hidden", name: "_method",            value: "post")
        input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
        input(type: "hidden", name: "mode",               value: target)

        button(type: "submit",
               title: hint,
               class: "sidebar-dock-row",
               style: "width:100%;display:flex;align-items:center;justify-content:space-between;" \
                      "padding:10px 12px;background:transparent;border:0;cursor:pointer;gap:10px;text-align:left") do
          div(style: "display:flex;align-items:center;gap:9px;min-width:0") do
            span(style: "width:7px;height:7px;border-radius:50%;background:#{dot};flex-shrink:0;" \
                        "box-shadow:0 0 0 2.5px #{live ? 'rgba(22,163,74,0.16)' : 'rgba(217,119,6,0.16)'}")
            div(style: "display:flex;flex-direction:column;gap:2px;min-width:0") do
              p(style: "font-size:12px;font-weight:600;color:#{INK};line-height:1.2;margin:0;white-space:nowrap") do
                plain label
              end
              p(style: "font-size:10.5px;font-weight:500;color:#{MUTED_TEXT};line-height:1.2;margin:0;white-space:nowrap") do
                plain env_sub
              end
            end
          end
          span(style: "font-size:11px;font-weight:600;color:#{MUTED_TEXT};white-space:nowrap;flex-shrink:0") do
            plain hint
          end
        end
      end
    end

    def dock_mode_locked_row
      env_sub = portal_sandbox_enabled? ? "Sandbox rail" : "Simulation rail"

      a(href: settings_path(tab: "verification"),
        class: "sidebar-dock-row",
        style: "display:flex;align-items:center;justify-content:space-between;" \
               "padding:10px 12px;text-decoration:none;gap:10px") do
        div(style: "display:flex;align-items:center;gap:9px;min-width:0") do
          span(style: "width:7px;height:7px;border-radius:50%;background:#d97706;flex-shrink:0;" \
                      "box-shadow:0 0 0 2.5px rgba(217,119,6,0.16)")
          div(style: "display:flex;flex-direction:column;gap:2px;min-width:0") do
            p(style: "font-size:12px;font-weight:600;color:#{INK};line-height:1.2;margin:0;white-space:nowrap") do
              plain "Test mode"
            end
            p(style: "font-size:10.5px;font-weight:500;color:#{MUTED_TEXT};line-height:1.2;margin:0;white-space:nowrap") do
              plain env_sub
            end
          end
        end
        span(style: "font-size:11px;font-weight:600;color:#3D47F5;white-space:nowrap;flex-shrink:0") do
          plain "Go live →"
        end
      end
    end

    def dock_tier_row(tier)
      tier_accent = case tier
      when 3 then "#16a34a"
      when 2 then "#3D47F5"
      else        "#6b7280"
      end

      a(href: settings_path(tab: "verification"),
        class: "sidebar-dock-row",
        style: "display:flex;align-items:center;justify-content:space-between;" \
               "padding:8.5px 12px;text-decoration:none;gap:8px") do
        div(style: "display:flex;align-items:center;gap:7px;min-width:0") do
          span(style: "font-size:10px;font-weight:700;padding:2px 6.5px;border-radius:5px;" \
                      "background:#{CARD_BG};border:1px solid #{BORDER_MED};color:#{tier_accent};flex-shrink:0") do
            plain "Tier #{tier}"
          end
          span(style: "font-size:11px;font-weight:500;color:#{MUTED_TEXT};white-space:nowrap;overflow:hidden;text-overflow:ellipsis") do
            plain tier == 3 ? "Verified account" : (tier == 2 ? "KYB in review" : "KYB required")
          end
        end
        if tier < 3
          span(style: "display:flex;width:12px;height:12px;color:#{SUBTLE_TEXT};flex-shrink:0") do
            render UI::Icon.new(:chev_right, class: "w-full h-full")
          end
        end
      end
    end

    def staff_status_dock
      div(style: "padding:10px 12px 12px;border-top:1px solid #{BORDER};flex-shrink:0") do
        div(class: "sidebar-dock-collapsed",
            style: "align-items:center;justify-content:center;padding:6px 0",
            title: "Internal Operations · Live") do
          span(style: "width:8px;height:8px;border-radius:50%;background:#3D47F5;" \
                      "box-shadow:0 0 0 3px rgba(61,71,245,0.16)")
        end

        div(class: "sidebar-tier-card",
            style: "display:flex;align-items:center;justify-content:space-between;" \
                   "padding:8px 11px;border-radius:10px;border:1px solid #{BORDER};background:#{SURFACE}") do
          div(style: "display:flex;align-items:center;gap:7px") do
            span(style: "width:6.5px;height:6.5px;border-radius:50%;background:#3D47F5;flex-shrink:0")
            span(style: "font-size:11.5px;font-weight:600;color:#{INK}") { plain "Internal Ops" }
          end
          span(style: "font-size:10.5px;font-weight:500;color:#{MUTED_TEXT}") { plain "Live rail" }
        end
      end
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
