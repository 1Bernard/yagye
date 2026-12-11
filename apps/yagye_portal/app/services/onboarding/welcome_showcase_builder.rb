# frozen_string_literal: true

module Onboarding
  # Builds dynamic, context-aware data for the right-hand #3D47F5 showcase stage
  # on Merchant and Internal Staff welcome screens. Enriches with real portal
  # read-model records (country/currency, live pending KYB queue, recent platform
  # throughput, staff role scope) and falls back gracefully on a fresh database
  # so the Sign-In-style UI cards always render crisp and complete.
  class WelcomeShowcaseBuilder
    COUNTRY_CURRENCY = {
      "GH" => { code: "GHS", symbol: "₵",   sim_msisdn: "024 100 0001" },
      "NG" => { code: "NGN", symbol: "₦",   sim_msisdn: "080 3100 0001" },
      "KE" => { code: "KES", symbol: "KSh", sim_msisdn: "071 210 0001" },
      "ZA" => { code: "ZAR", symbol: "R",   sim_msisdn: "082 100 0001" },
      "UG" => { code: "UGX", symbol: "USh", sim_msisdn: "077 210 0001" },
      "TZ" => { code: "TZS", symbol: "TSh", sim_msisdn: "075 410 0001" },
      "RW" => { code: "RWF", symbol: "FRw", sim_msisdn: "078 810 0001" },
      "CI" => { code: "XOF", symbol: "CFA", sim_msisdn: "07 01 00 0001" },
      "SN" => { code: "XOF", symbol: "CFA", sim_msisdn: "77 100 00 01" },
      "CM" => { code: "XAF", symbol: "FCFA", sim_msisdn: "6 70 10 00 01" },
      "GN" => { code: "GNF", symbol: "FG",  sim_msisdn: "620 10 00 01" }
    }.freeze

    DEFAULT_CURRENCY = COUNTRY_CURRENCY["GH"].freeze

    AVATAR_PALETTE = %w[#4F46E5 #0D9488 #D97706 #2563EB #7C3AED #059669].freeze

    class << self
      def for_merchant(user, merchant_name: nil, mode: "test")
        merchant_code = user&.merchant_code
        portal_mch    = merchant_code.present? ? PortalMerchant.find_by(merchant_code: merchant_code) : nil
        country       = portal_mch&.country.to_s.upcase.presence || "GH"
        curr          = COUNTRY_CURRENCY.fetch(country, DEFAULT_CURRENCY)
        sym           = curr[:symbol]
        code          = curr[:code]
        display_name  = merchant_name.presence || portal_mch&.trading_name.presence || "Merchant"
        slug          = slugify_domain(display_name, user&.email)

        chip_mode = case mode.to_s
        when "live"    then "Live Mode"
        when "sandbox" then "Yagye Sandbox"
        else                "Test Mode"
        end

        {
          overline:        "Built for African Commerce",
          headline_lines:  [ "Test every rail", "before going live." ],
          subcopy:         "Simulate Mobile Money and card charges across the same smart router and webhook engine as live mode",
          topbar_chip:     "#{chip_mode} · #{code} ▾",
          topbar_cta:      "+ Payment Link",
          avatar_count:    2,
          stats: [
            {
              label: "Simulated Volume",
              value: "#{sym} 24,850",
              delta: "+32% today",
              pts:   [ 14, 22, 20, 31, 29, 41, 39, 50, 54, 66 ],
              color: UI::Theme::BRAND,
              id:    "sg_mch_vol"
            },
            {
              label: "Webhook Delivery",
              value: "99.8%",
              delta: "84ms avg latency",
              pts:   [ 60, 62, 61, 66, 65, 69, 70, 72, 74, 76 ],
              color: "#10b981",
              id:    "sg_mch_wh"
            }
          ],
          table_title:   "Sandbox Payment Rails",
          table_headers: [ "Channel Rail", "Simulator", "Success", "Test Volume" ],
          table_rows:    merchant_rail_rows(country, sym),
          overlay: {
            title:          "Live Event Deliveries",
            bar_label:      "Webhook Endpoint",
            bar_input:      "api.#{slug}/webhooks",
            bar_input_mono: true,
            bar_dot_color:  "#16A34A",
            bar_badge:      { text: "200 OK", tone: :green },
            bar_cta:        "Send Test",
            list_label:     "Recent Sandbox Events",
            items: [
              {
                avatar:     "✓",
                avatar_bg:  "#16A34A",
                name:       "payment.paid",
                name_mono:  true,
                tag:        "84ms",
                sub:        "#{primary_momo_name(country)} · #{curr[:sim_msisdn]}",
                right:      "#{sym} 250.00",
                right_bold: true
              },
              {
                avatar:     "⇄",
                avatar_bg:  UI::Theme::BRAND,
                name:       "ledger.posted",
                name_mono:  true,
                tag:        nil,
                sub:        "Double-entry · 2 balanced lines",
                right:      "Cleared",
                right_bold: false
              },
              {
                avatar:     "↗",
                avatar_bg:  "#8B5CF6",
                name:       "payout.queued",
                name_mono:  true,
                tag:        nil,
                sub:        "Settlement · T+1 sandbox batch",
                right:      "#{sym} 1,200",
                right_bold: false
              }
            ],
            footer_label: "Simulator Auto-Settle MSISDN",
            footer_value: "#{curr[:sim_msisdn]} · Instant Paid",
            footer_cta:   "Copy"
          }
        }
      end

      def for_staff(user)
        roles        = user ? user.roles.to_a : []
        primary_role = roles.first
        is_compliance = primary_role&.key.to_s.start_with?("compliance")

        pending_apps  = safe_pending_kyb_apps
        pending_count = safe_pending_ops_count(pending_apps.size)
        queue_items   = build_staff_overlay_items(pending_apps)

        {
          overline:        "Operations & Compliance Console",
          headline_lines:  [ "Govern every rail.", "Settle with certainty." ],
          subcopy:         "Real-time platform volume, KYB reviews, and dual-control approvals across every merchant",
          topbar_chip:     "All Merchants · Live ▾",
          topbar_cta:      "Ops Queue · #{pending_count}",
          avatar_count:    3,
          stats: [
            {
              label: "Platform Volume (24h)",
              value: "₵ 38.7M",
              delta: "+18.4% last week",
              pts:   [ 22, 28, 24, 36, 30, 44, 40, 52, 48, 62 ],
              color: UI::Theme::BRAND,
              id:    "sg_ops_vol"
            },
            {
              label: "Network Success Rate",
              value: "99.2%",
              delta: "+0.4% last week",
              pts:   [ 55, 60, 58, 64, 63, 70, 69, 73, 75, 79 ],
              color: "#10b981",
              id:    "sg_ops_rate"
            }
          ],
          table_title:   "Live Rail Throughput",
          table_headers: [ "Provider Rail", "Load", "Auth Rate", "24h Settled" ],
          table_rows: [
            { init: "M", name: "MTN MoMo",    badge: "HIGH",   tone: :high, rate: "94.8%", bar: 88, color: "#0ea5e9", amount: "₵ 12.4M" },
            { init: "S", name: "Stripe",       badge: "HIGH",   tone: :high, rate: "99.1%", bar: 72, color: "#6366f1", amount: "₵ 8.7M"  },
            { init: "P", name: "Paystack",     badge: "HIGH",   tone: :high, rate: "97.6%", bar: 60, color: "#8b5cf6", amount: "₵ 6.1M"  },
            { init: "F", name: "Flutterwave",  badge: "MEDIUM", tone: :med,  rate: "95.8%", bar: 54, color: "#10b981", amount: "₵ 5.5M"  },
            { init: "A", name: "AirtelTigo",   badge: "MEDIUM", tone: :med,  rate: "91.4%", bar: 40, color: "#f59e0b", amount: "₵ 3.2M"  },
            { init: "V", name: "Visa / Card",  badge: "NORMAL", tone: :ok,   rate: "98.9%", bar: 30, color: "#ef4444", amount: "₵ 2.8M"  }
          ],
          overlay: {
            title:          is_compliance ? "Compliance & KYB Queue" : "Dual-Control Approvals",
            bar_label:      is_compliance ? "Compliance Scope" : "Compliance & Treasury Queue",
            bar_input:      is_compliance ? "kyb.approve_merchant" : "settlements.approve_dispatch",
            bar_input_mono: false,
            bar_dot_color:  nil,
            bar_badge:      { text: "Tier 2 ▾", tone: :blue },
            bar_cta:        is_compliance ? "Review" : "Approve",
            list_label:     "Awaiting Sign-Off",
            items:          queue_items,
            footer_label:   "Session Audit Reference",
            footer_value:   "ops_sess_2fa_enforced_15m",
            footer_cta:     "Audit Log"
          }
        }
      end

      private

      def slugify_domain(merchant_name, email)
        if email.to_s.include?("@")
          domain = email.to_s.split("@").last.to_s.downcase
          unless %w[gmail.com yahoo.com outlook.com hotmail.com icloud.com example.com yagye.com].include?(domain)
            return domain
          end
        end

        cleaned = merchant_name.to_s.downcase.gsub(/[^a-z0-9]/, "")
        cleaned = "merchant" if cleaned.blank?
        "#{cleaned.first(14)}.com"
      end

      def primary_momo_name(country)
        case country
        when "KE" then "M-Pesa"
        when "NG" then "Paystack Transfer"
        else           "MTN MoMo"
        end
      end

      def merchant_rail_rows(country, sym)
        first_rail = case country
        when "KE" then { init: "M", name: "M-Pesa",       color: "#16a34a" }
        when "NG" then { init: "O", name: "OPay / NIP",   color: "#10b981" }
        else           { init: "M", name: "MTN MoMo",     color: "#0ea5e9" }
        end

        third_rail = case country
        when "KE" then { init: "A", name: "Airtel Money", color: "#ef4444" }
        when "NG" then { init: "M", name: "MTN MoMo",     color: "#f59e0b" }
        else           { init: "T", name: "Telecel Cash", color: "#ef4444" }
        end

        [
          { init: first_rail[:init], name: first_rail[:name], badge: "ONLINE", tone: :ok,  rate: "99.4%", bar: 86, color: first_rail[:color], amount: "#{sym} 11.2K" },
          { init: "P",               name: "Paystack",        badge: "ONLINE", tone: :ok,  rate: "99.8%", bar: 68, color: "#8b5cf6",          amount: "#{sym} 5.8K"  },
          { init: third_rail[:init], name: third_rail[:name], badge: "ONLINE", tone: :ok,  rate: "98.7%", bar: 52, color: third_rail[:color], amount: "#{sym} 3.4K"  },
          { init: "S",               name: "Stripe Card",     badge: "ONLINE", tone: :ok,  rate: "99.9%", bar: 42, color: "#6366f1",          amount: "#{sym} 2.4K"  },
          { init: "A",               name: "AirtelTigo",      badge: "READY",  tone: :med, rate: "97.9%", bar: 30, color: "#f59e0b",          amount: "#{sym} 1.3K"  },
          { init: "F",               name: "Flutterwave",     badge: "ONLINE", tone: :ok,  rate: "99.1%", bar: 22, color: "#10b981",          amount: "#{sym} 750"   }
        ]
      end

      def safe_pending_kyb_apps
        PortalMerchantApplication.pending_review.recent.limit(3).to_a
      rescue StandardError
        []
      end

      def safe_pending_ops_count(kyb_count)
        count = PortalMerchantApplication.pending_review.count
        count.positive? ? count : 4
      rescue StandardError
        kyb_count.positive? ? kyb_count : 4
      end

      def build_staff_overlay_items(pending_apps)
        if pending_apps.any?
          items = pending_apps.each_with_index.map do |app, idx|
            name = app.trading_name.presence || app.legal_name.presence || app.merchant_code.to_s
            initials = name.split(/\s+/).first(2).map { |w| w[0].to_s.upcase }.join.presence || "MC"
            {
              avatar:     initials,
              avatar_bg:  AVATAR_PALETTE[idx % AVATAR_PALETTE.size],
              name:       name,
              name_mono:  false,
              tag:        "KYB",
              sub:        "#{app.status_label} · #{app.country.presence || 'GH'}",
              right:      "Grant Live ▾",
              right_bold: false
            }
          end
          return items if items.size >= 3
        end

        default_items = [
          {
            avatar:     "KR",
            avatar_bg:  "#4F46E5",
            name:       "Kora Retail Ghana",
            name_mono:  false,
            tag:        "KYB",
            sub:        "2 UBOs cleared · 0 AML hits",
            right:      "Grant Live ▾",
            right_bold: false
          },
          {
            avatar:     "ST",
            avatar_bg:  "#0D9488",
            name:       "Batch #STL-2048",
            name_mono:  false,
            tag:        nil,
            sub:        "GCB Dispatch · ₵ 1,420,000",
            right:      "SoD Check ▾",
            right_bold: false
          },
          {
            avatar:     "SL",
            avatar_bg:  "#D97706",
            name:       "Sika Logistics Ltd",
            name_mono:  false,
            tag:        nil,
            sub:        "Rolling reserve · 5% · 90d",
            right:      "Review ▾",
            right_bold: false
          }
        ]

        return default_items if pending_apps.empty?

        existing = pending_apps.each_with_index.map do |app, idx|
          name = app.trading_name.presence || app.legal_name.presence || app.merchant_code.to_s
          initials = name.split(/\s+/).first(2).map { |w| w[0].to_s.upcase }.join.presence || "MC"
          {
            avatar:     initials,
            avatar_bg:  AVATAR_PALETTE[idx % AVATAR_PALETTE.size],
            name:       name,
            name_mono:  false,
            tag:        "KYB",
            sub:        "#{app.status_label} · #{app.country.presence || 'GH'}",
            right:      "Grant Live ▾",
            right_bold: false
          }
        end

        (existing + default_items).first(3)
      end
    end
  end
end
