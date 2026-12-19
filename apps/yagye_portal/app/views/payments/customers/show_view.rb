# frozen_string_literal: true

module Payments
  module Customers
    class ShowView < ApplicationComponent
      include UI::Theme
      include Payments::CustomersHelper

      SEGMENT_CFG = {
        new:        { label: "New",        css: "bg-blue-50 text-blue-700 border-blue-200" },
        high_value: { label: "High-value", css: "bg-purple-50 text-purple-700 border-purple-200" },
        churned:    { label: "Churned",    css: "bg-gray-100 text-gray-500 border-gray-200" }
      }.freeze

      def initialize(customer:, stat: nil, network: nil, back_path: nil, behaviour: nil)
        @c         = customer
        @stat      = stat
        @network   = network
        @back_path = back_path
        @beh       = behaviour
      end

      def view_template
        label = @c["name"].presence || @c["merchant_customer_ref"] || @c["id"]&.first(12) || "Customer"
        render Layout::Shell.new(
          active_nav:  :customers,
          title:       label,
          breadcrumbs: [
            { label: "Customers", href: @back_path || customers_path },
            { label: label }
          ]
        ) do
          render UI::Grid.new(columns: :sidebar) do
            left_column
            right_column
          end
        end
      end

      private

      def left_column
        div(class: "flex flex-col gap-5") do
          hero_card
          details_card
          payments_link_card if @c["merchant_customer_ref"].present?
        end
      end

      def right_column
        div(class: "flex flex-col gap-5") do
          kyc_card
          behaviour_card if @beh&.fetch("computed", false)
          velocity_card if !card_customer? && velocity_limits_for(@c["kyc_tier"])
        end
      end

      def hero_card
        tier  = { "tier_1" => 1, "tier_2" => 2, "tier_3" => 3 }.fetch(@c["kyc_tier"], 0)
        css   = tier >= 2 ? "bg-green-50 text-green-700" : tier == 1 ? "bg-amber-50 text-amber-700" : "bg-gray-100 text-gray-500"
        ref   = @c["merchant_customer_ref"] || "—"
        logo  = Payment::PROVIDER_LOGOS[@network.to_s]
        segs  = customer_segments(@stat)

        div(class: "#{SURFACE_CARD} px-8 py-7") do
          div(class: "flex items-start justify-between mb-5") do
            div do
              p(class: "#{TYPE_CAPTION} mb-1") { plain @c["name"].present? ? "Name" : "Merchant reference" }
              p(class: "#{TYPE_TITLE} text-gray-900 #{@c['name'].present? ? '' : 'font-mono'}") { plain(@c["name"].presence || ref) }
              p(class: "#{TYPE_CAPTION} font-mono mt-0.5") { plain ref } if @c["name"].present?
              if segs.any?
                div(class: "flex items-center gap-1.5 mt-2 flex-wrap") do
                  segs.each do |seg|
                    cfg = SEGMENT_CFG[seg]
                    span(class: "#{BADGE} border #{cfg[:css]}") { plain cfg[:label] }
                  end
                end
              end
            end
            div(class: "flex items-center gap-2 flex-shrink-0") do
              if logo
                div(class: "w-7 h-7 rounded-full bg-white border border-gray-100 flex items-center justify-center overflow-hidden p-0.5",
                    title: Payment::PROVIDERS.fetch(@network.to_s, "")) do
                  img(src: asset_path(logo), alt: Payment::PROVIDERS.fetch(@network.to_s, @network.to_s), class: "w-full h-full object-contain")
                end
              end
              span(class: "#{BADGE} #{css}") { plain "KYC Tier #{tier}" }
            end
          end

          div(class: "grid grid-cols-3 gap-[1px] bg-gray-100 rounded-xl overflow-hidden") do
            ref       = @c["merchant_customer_ref"]
            ref_label = ref.to_s.match?(/\A\+?\d[\d\s\-]{6,}\z/) ? "MoMo" : "Ref"
            meta_cell("ID",      @c["id"]&.first(16) || "—", mono: true)
            meta_cell(ref_label, ref || "—", mono: true)
            meta_cell("Email",   @c["email"] || "—")
          end

          if @stat && @stat[:payment_count].to_i.positive?
            div(class: "mt-4 pt-4 border-t border-gray-100 grid grid-cols-3 gap-4") do
              div do
                p(class: TYPE_CAPTION) { plain "Total spent" }
                vols = (@stat[:volumes] || {}).select { |_, v| v.to_i.positive? }
                if vols.any?
                  div(class: "flex flex-col gap-px mt-0.5") do
                    vols.each do |cur, amount|
                      p(class: "text-[15px] font-bold text-gray-900 tabular-nums") do
                        plain format_money(amount, currency: cur)
                      end
                    end
                  end
                else
                  p(class: "text-[15px] font-bold text-gray-900 tabular-nums mt-0.5") { plain "—" }
                end
              end
              div do
                p(class: TYPE_CAPTION) do
                  plain "Transactions"
                  if @stat[:refunded_count].to_i.positive?
                    span(class: "ml-1 text-amber-600") { plain "(#{@stat[:refunded_count]} refunded)" }
                  end
                end
                p(class: "text-[15px] font-bold text-gray-900 tabular-nums mt-0.5") { plain @stat[:payment_count].to_s }
              end
              div do
                p(class: TYPE_CAPTION) { plain "Last payment" }
                p(class: "text-[15px] font-bold text-gray-900 mt-0.5") do
                  plain fmt_date(@stat[:last_payment_at])
                end
              end
            end
          end
        end
      end

      def details_card
        render UI::Card.new do |card|
          card.header("Customer details")
          card.body(padding: false) do
            render UI::DetailList.new do |list|
              list.row("Customer ID",   @c["id"] || "—", mono: true, stacked: true)
              list.row("Name",          @c["name"] || "—")
              list.row("Email",         @c["email"] || "—")
              ref       = @c["merchant_customer_ref"]
              ref_label = mobile_money_customer? ? "MoMo MSISDN" : "Customer ref"
              list.row(ref_label, ref || "—", mono: true)
              list.row("Contact phone", @c["msisdn"] || "—", mono: true) if @c["msisdn"].present? && @c["msisdn"] != @c["merchant_customer_ref"]
              list.row("Payment method") { payment_method_row }
              network_row(list) if mobile_money_customer? && @network.present?
              list.row("First seen via") { first_seen_via_row }
              ts = @c["inserted_at"] || @c["created_at"]
              list.row("Created", fmt_datetime_utc(ts ? Time.parse(ts) : nil))
            end
          end
        end
      end

      def payments_link_card
        render UI::Card.new do |card|
          card.header("Payments")
          card.body do
            div(class: "flex items-center justify-between") do
              div do
                p(class: TYPE_BODY_MD) do
                  if @stat && @stat[:payment_count].to_i.positive?
                    plain "#{@stat[:payment_count]} transaction#{"s" if @stat[:payment_count] != 1} on record"
                  else
                    plain "No payments recorded yet"
                  end
                end
                if @stat && (@stat[:volumes] || {}).any? { |_, v| v.to_i.positive? }
                  parts = (@stat[:volumes] || {}).filter_map { |cur, v| format_money(v, currency: cur) if v.to_i.positive? }
                  p(class: "#{TYPE_CAPTION} mt-[2px]") { plain "Total: #{parts.join(' + ')}" }
                end
              end
              a(href: payments_path(q: @c["merchant_customer_ref"]),
                class: "inline-flex items-center gap-[5px] px-3 h-8 border border-gray-200 rounded-[9px] " \
                       "text-[12.5px] font-medium text-gray-600 bg-white no-underline hover:border-gray-400 " \
                       "transition-colors flex-shrink-0") do
                render UI::Icon.new(:eye, class: "w-3 h-3")
                plain "View payments"
              end
            end
          end
        end
      end

      KYC_TIERS = [
        { n: 1, label: "Tier 1", momo_desc: "Mobile number verified by network", card_desc: "Email address verified" },
        { n: 2, label: "Tier 2", momo_desc: "Name and national ID verified",     card_desc: "Name and national ID verified" },
        { n: 3, label: "Tier 3", momo_desc: "Address and liveness confirmed",    card_desc: "Address and liveness confirmed" }
      ].freeze

      KYC_CFG = {
        accent:      GREEN,
        icon_bg:     "rgba(22,163,74,0.08)",
        icon_border: "rgba(22,163,74,0.20)",
        badge_bg:    "rgba(22,163,74,0.10)"
      }.freeze

      def kyc_card
        tier = { "tier_1" => 1, "tier_2" => 2, "tier_3" => 3 }.fetch(@c["kyc_tier"], 0)

        div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
          div(class: "px-6 py-5 border-b border-gray-100") do
            p(class: TYPE_TITLE) { plain "KYC Status" }
          end

          KYC_TIERS.each do |t|
            done    = t[:n] < tier
            current = t[:n] == tier
            cfg     = KYC_CFG

            div(class: "flex items-center gap-4 px-6 py-[15px] border-b border-gray-50 last:border-0") do
              if done
                div(class: "w-8 h-8 rounded-xl flex items-center justify-center flex-shrink-0",
                    style: "background:#{cfg[:icon_bg]};border:1px solid #{cfg[:icon_border]}") do
                  span(class: "flex w-[14px] h-[14px]", style: "color:#{cfg[:accent]}") do
                    render UI::Icon.new(:check, class: "w-full h-full")
                  end
                end
              elsif current
                div(class: "w-8 h-8 rounded-xl flex items-center justify-center flex-shrink-0",
                    style: "background:#{cfg[:icon_bg]};border:1.5px solid #{cfg[:accent]}") do
                  div(style: "width:7px;height:7px;border-radius:50%;background:#{cfg[:accent]}")
                end
              else
                div(class: "w-8 h-8 rounded-xl bg-gray-100 border border-gray-200 flex items-center justify-center flex-shrink-0") do
                  span(class: "text-[11px] font-bold text-gray-300") { plain t[:n].to_s }
                end
              end

              div(class: "flex-1 min-w-0") do
                p(class: "text-[13px] #{done || current ? 'font-semibold text-gray-900' : 'font-medium text-gray-400'}") do
                  plain t[:label]
                end
                p(class: TYPE_CAPTION) { plain card_customer? ? t[:card_desc] : t[:momo_desc] }
              end

              if done
                span(class: "#{BADGE} #{STATUS_SUCCESS} flex-shrink-0") { plain "Done" }
              elsif current
                span(class: "#{BADGE} flex-shrink-0",
                     style: "background:#{cfg[:badge_bg]};color:#{cfg[:accent]}") { plain "Current" }
              else
                span(class: "#{BADGE} #{STATUS_NEUTRAL} flex-shrink-0") { plain "Locked" }
              end
            end
          end
        end
      end

      CLV_TREND_CFG = {
        "growing"  => { label: "Growing",   css: "bg-green-50 text-green-700" },
        "stable"   => { label: "Stable",    css: "bg-blue-50 text-blue-700" },
        "declining"=> { label: "Declining", css: "bg-amber-50 text-amber-700" },
        "new"      => { label: "New",       css: "bg-gray-100 text-gray-500" }
      }.freeze

      CHURN_RISK_CFG = {
        "low"    => { label: "Low",    css: "bg-green-50 text-green-700" },
        "medium" => { label: "Medium", css: "bg-amber-50 text-amber-700" },
        "high"   => { label: "High",   css: "bg-red-50 text-red-700" }
      }.freeze

      def behaviour_card
        b = @beh
        return unless b&.fetch("computed", false)

        render UI::Card.new do |card|
          card.header("Behavioural Signals")
          card.body(padding: false) do
            render UI::DetailList.new do |list|
              # Recency
              days = b["days_since_last_payment"]
              list.row("Last payment") do
                if b["last_payment_at"]
                  span(class: "text-[12.5px] text-gray-700") do
                    plain fmt_date(Time.parse(b["last_payment_at"]))
                    plain " (#{days}d ago)" if days
                  end
                else
                  plain "—"
                end
              end

              # Volume trend
              trend = b["clv_trend"]
              list.row("Volume trend") do
                cfg = CLV_TREND_CFG[trend]
                if cfg
                  span(class: "#{BADGE} #{cfg[:css]}") { plain cfg[:label] }
                else
                  plain "—"
                end
              end

              # Activity counts — three separate rows for readability
              total = b["payment_count_total"].to_i
              if total.positive?
                list.row("Payments (last 30d)") { plain b["payment_count_30d"].to_s }
                list.row("Payments (last 90d)") { plain b["payment_count_90d"].to_s }
                list.row("Payments (all time)") { plain total.to_s }
              end

              # Total spend from customer stat
              if @stat && (@stat[:volumes] || {}).any? { |_, v| v.to_i.positive? }
                parts = (@stat[:volumes] || {}).filter_map { |cur, v| format_money(v, currency: cur) if v.to_i.positive? }
                list.row("Total spend") { plain parts.join(" + ") }
              end

              # Preferred method
              list.row("Preferred method") { plain b["preferred_method"]&.humanize || "—" }

              # Invoice intelligence (shown only when the customer has invoices)
              if b["invoice_count"].to_i.positive?
                rate = b["invoice_response_rate"]
                rate_pct = rate ? "#{(rate.to_f * 100).round}%" : "—"
                list.row("Invoice response rate") { plain rate_pct }

                days_to_pay = b["avg_invoice_payment_days"]
                list.row("Avg days to pay invoice") do
                  plain days_to_pay ? "#{days_to_pay.to_f.round(1)}d" : "—"
                end
              end

              # Checkout friction (shown only for invoice customers with sessions)
              fric = b["avg_sessions_per_payment"]
              if fric
                list.row("Avg checkout attempts") { plain fric.to_f.round(1).to_s }
              end

              # Lapsed flag
              if b["is_lapsed"]
                list.row("Status") do
                  span(class: "#{BADGE} #{STATUS_NEUTRAL}") { plain "Lapsed (60d+ silent)" }
                end
              end

              # Churn risk (ML-backed score from yagye_scoring)
              churn_risk = b["churn_risk"]
              if churn_risk.present?
                churn_cfg = CHURN_RISK_CFG[churn_risk]
                list.row("Churn risk") do
                  if churn_cfg
                    span(class: "#{BADGE} #{churn_cfg[:css]}") { plain churn_cfg[:label] }
                  else
                    plain "—"
                  end
                end
              end
            end

            customer_id = @customer["id"]
            if customer_id.present?
              a(href:  ai_insight_customer_path(customer_id),
                class: "flex items-center justify-center gap-2 w-full py-3 border-t border-gray-100 " \
                       "text-[12.5px] font-semibold transition-colors hover:bg-gray-50 rounded-b-2xl no-underline",
                style: "color:#{BRAND_DARK}",
                data:  { turbo_frame: "drawer-frame" }) do
                span(style: "color:#{BRAND_DARK}") { plain "✦" }
                plain "AI Customer Insight"
              end
            end
          end
        end
      end

      def velocity_card
        return unless @stat
        limits = velocity_limits_for(@c["kyc_tier"])
        return unless limits

        # BoG velocity limits apply to GHS mobile money only — exclude foreign-currency card payments.
        ghs_today  = (@stat[:today_volumes] || {})["GHS"].to_i
        ghs_mtd    = (@stat[:mtd_volumes]   || {})["GHS"].to_i
        today_pct  = [ (ghs_today.to_f / limits[:daily]  * 100).round, 100 ].min
        month_pct  = [ (ghs_mtd.to_f   / limits[:monthly] * 100).round, 100 ].min
        bar_color  = ->(pct) { pct >= 100 ? RED : pct >= 80 ? AMBER : GREEN }

        render UI::Card.new do |card|
          card.header("Velocity (BoG limits — GHS only)")
          card.body do
            div(class: "flex flex-col gap-4") do
              velocity_bar(
                label:   "Today",
                current: ghs_today,
                limit:   limits[:daily],
                pct:     today_pct,
                color:   bar_color.call(today_pct)
              )
              velocity_bar(
                label:   "This month",
                current: ghs_mtd,
                limit:   limits[:monthly],
                pct:     month_pct,
                color:   bar_color.call(month_pct)
              )
            end
          end
        end
      end

      def velocity_bar(label:, current:, limit:, pct:, color:)
        div do
          div(class: "flex items-center justify-between mb-1.5") do
            span(class: TYPE_CAPTION) { plain label }
            span(class: "text-[11.5px] font-medium text-gray-700 tabular-nums") do
              plain "#{format_ghs(current)} / #{format_ghs(limit)}"
            end
          end
          div(class: "h-2 bg-gray-100 rounded-full overflow-hidden") do
            div(class: "h-full rounded-full transition-all",
                style: "width:#{pct}%;background:#{color}")
          end
        end
      end

      VIA_CFG = {
        "payment_link" => { label: "Payment Link", css: "bg-indigo-50 text-indigo-700" },
        "api"          => { label: "API",           css: "bg-gray-100 text-gray-600" },
        "invoice"      => { label: "Invoice",       css: "bg-amber-50 text-amber-700" }
      }.freeze

      def first_seen_via_row
        cfg = VIA_CFG[@c["first_seen_via"] || "api"]
        if cfg
          span(class: "#{BADGE} #{cfg[:css]}") { plain cfg[:label] }
        else
          plain "—"
        end
      end

      def card_customer?
        @c["merchant_customer_ref"].to_s.include?("@")
      end

      def mobile_money_customer?
        !card_customer? &&
          (@network.present? || @c["merchant_customer_ref"].to_s.match?(/\A\+?\d[\d\s\-]{6,}\z/))
      end

      def payment_method_row
        if card_customer?
          div(class: "flex items-center gap-1.5") do
            span(class: "w-3.5 h-3.5 text-gray-400") { render UI::Icon.new(:credit_card, class: "w-full h-full") }
            plain "Card"
          end
        elsif mobile_money_customer?
          div(class: "flex items-center gap-1.5") do
            span(class: "w-3.5 h-3.5 text-gray-400") { render UI::Icon.new(:phone, class: "w-full h-full") }
            plain "Mobile Money"
          end
        else
          plain "—"
        end
      end

      def network_row(list)
        logo = Payment::PROVIDER_LOGOS[@network.to_s]
        name = Payment::PROVIDERS.fetch(@network.to_s, @network.to_s.humanize)
        list.row("Network") do
          div(class: "flex items-center gap-1.5") do
            if logo
              div(class: "w-5 h-5 rounded-full bg-white border border-gray-100 flex items-center justify-center overflow-hidden p-0.5 flex-shrink-0") do
                img(src: asset_path(logo), alt: name, class: "w-full h-full object-contain")
              end
            end
            plain name
          end
        end
      end
    end
  end
end
