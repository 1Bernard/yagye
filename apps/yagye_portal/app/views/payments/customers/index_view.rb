# frozen_string_literal: true

module Payments
  module Customers
    class IndexView < ApplicationComponent
      include UI::Theme
      include Payments::CustomersHelper

      SEGMENT_CFG = {
        new:        { label: "New",        css: "bg-blue-50 text-blue-700" },
        high_value: { label: "High-value", css: "bg-purple-50 text-purple-700" },
        churned:    { label: "Churned",    css: "bg-gray-100 text-gray-500" }
      }.freeze

      VELOCITY_CFG = {
        ok:        { label: "OK",         css: "bg-green-50 text-green-700" },
        near_limit: { label: "Near limit", css: "bg-amber-50 text-amber-700" },
        at_limit:  { label: "At limit",   css: "bg-red-50 text-red-700" },
        unknown:   { label: "—",          css: "bg-gray-100 text-gray-400" }
      }.freeze

      VIA_CFG = {
        "payment_link" => { label: "Payment Link", css: "bg-indigo-50 text-indigo-700" },
        "api"          => { label: "API",           css: "bg-gray-100 text-gray-600" },
        "invoice"      => { label: "Invoice",       css: "bg-amber-50 text-amber-700" }
      }.freeze

      def initialize(customers:, query: nil, via: nil, stats: {}, networks: {}, back_path: nil, merchant: nil)
        @customers = customers
        @query     = query
        @via       = via
        @stats     = stats
        @networks  = networks
        @back_path = back_path
        @merchant  = merchant
      end

      def view_template
        merchant_name = @merchant&.trading_name.presence || @merchant&.legal_name
        title    = merchant_name ? "#{merchant_name} — Customers" : "Customers"
        subtitle = merchant_name \
          ? "Customers of #{merchant_name}" \
          : "All customers who have transacted through your account"

        render Layout::Shell.new(active_nav: :customers, title: title, subtitle: subtitle) do
          if @back_path
            div(class: "mb-4") do
              a(href: @back_path, class: "inline-flex items-center gap-1.5 text-[12.5px] text-gray-500 hover:text-gray-700") do
                render UI::Icon.new(:arrow_left, class: "w-3.5 h-3.5")
                plain "Back to #{merchant_name}"
              end
            end
          end

          render UI::PageHeader.new(
            title:    title,
            subtitle: "Customers are created automatically when a payment is initiated or an invoice is issued."
          )

          customers_table
        end
      end

      private

      def customers_table
        stats      = @stats
        networks   = @networks
        seg_fn     = method(:customer_segments)
        vel_fn     = method(:velocity_status)
        fmt_ghs    = method(:format_ghs)

        render UI::Datatable.new(
          records:       @customers,
          pagy:          nil,
          empty_message: empty_msg
        ) do |t|
          t.header { toolbar }

          t.column("Customer", class: "min-w-[180px]") do |c|
            ref    = c["merchant_customer_ref"] || c["id"]&.first(12) || "—"
            name   = c["name"].presence
            email  = c["email"].presence
            s      = stats[ref]
            segs   = seg_fn.call(s)
            via    = VIA_CFG[c["first_seen_via"]]
            div do
              div(class: "flex items-center gap-1.5 flex-wrap") do
                p(class: "text-[13px] font-medium text-gray-900 #{name ? '' : 'font-mono'}") { plain(name || ref) }
                segs.each do |seg|
                  cfg = SEGMENT_CFG[seg]
                  span(class: "inline-flex items-center px-1.5 py-px rounded text-[10px] font-semibold #{cfg[:css]}") do
                    plain cfg[:label]
                  end
                end
                if via
                  span(class: "inline-flex items-center px-1.5 py-px rounded text-[10px] font-medium #{via[:css]}") do
                    plain via[:label]
                  end
                end
              end
              div(class: "flex flex-col gap-px mt-0.5") do
                p(class: "text-[11px] text-gray-400 font-mono") { plain ref } if name
                p(class: "text-[11px] text-gray-400") { plain email } if email
              end
            end
          end

          t.column("Payment Method") do |c|
            ref = c["merchant_customer_ref"]
            if ref.to_s.include?("@")
              div(class: "flex items-center gap-1.5") do
                span(class: "w-4 h-4 text-gray-400 flex-shrink-0") do
                  render UI::Icon.new(:credit_card, class: "w-full h-full")
                end
                span(class: "text-[11.5px] text-gray-600") { plain "Card" }
              end
            elsif networks[ref].present? || ref.to_s.match?(/\A\+?\d[\d\s\-]{6,}\z/)
              div(class: "flex items-center gap-1.5") do
                span(class: "w-4 h-4 text-gray-400 flex-shrink-0") do
                  render UI::Icon.new(:phone, class: "w-full h-full")
                end
                span(class: "text-[11.5px] text-gray-600") { plain "Mobile Money" }
              end
            else
              span(class: "text-gray-400 text-[12px]") { plain "—" }
            end
          end

          t.column("KYC Tier") do |c|
            tier = { "tier_1" => 1, "tier_2" => 2, "tier_3" => 3 }.fetch(c["kyc_tier"], 0)
            css  = case tier
            when 2 then "bg-green-50 text-green-700"
            when 1 then "bg-amber-50 text-amber-700"
            else        "bg-gray-100 text-gray-500"
            end
            span(class: "inline-flex items-center px-2 py-0.5 rounded-full text-[11px] font-medium #{css}") do
              plain "Tier #{tier}"
            end
          end

          t.column("Velocity") do |c|
            ref = c["merchant_customer_ref"]
            s   = stats[ref]
            pm  = if ref.to_s.include?("@")
              "card"
            elsif networks[ref].present? || ref.to_s.match?(/\A\+?\d[\d\s\-]{6,}\z/)
              "mobile_money"
            else
              "unknown"
            end
            status = vel_fn.call(s, c["kyc_tier"], payment_method: pm)
            if %i[near_limit at_limit].include?(status)
              cfg = VELOCITY_CFG[status]
              span(class: "inline-flex items-center px-2 py-0.5 rounded-full text-[11px] font-medium #{cfg[:css]}") do
                plain cfg[:label]
              end
            else
              span(class: "text-gray-400 text-[12px]") { plain "—" }
            end
          end

          t.column("Total Spent", class: "text-right tabular-nums") do |c|
            ref = c["merchant_customer_ref"]
            s   = stats[ref]
            vols = s&.dig(:volumes) || {}
            if vols.any? { |_, v| v.to_i.positive? }
              div(class: "text-right flex flex-col gap-px") do
                vols.each do |cur, amount|
                  next unless amount.to_i.positive?
                  mtd = s.dig(:mtd_volumes, cur).to_i
                  p(class: "text-[13px] font-semibold text-gray-900 tabular-nums") do
                    plain format_money(amount, currency: cur)
                  end
                  if mtd.positive? && mtd != amount
                    p(class: "text-[11px] text-gray-400") do
                      plain "#{format_money(mtd, currency: cur)} this month"
                    end
                  end
                end
              end
            else
              span(class: "text-gray-400 text-[12px]") { plain "—" }
            end
          end

          t.column("Transactions", class: "text-right tabular-nums") do |c|
            msisdn = c["merchant_customer_ref"]
            s      = stats[msisdn]
            if s
              div(class: "text-right") do
                p(class: "text-[13px] font-medium text-gray-900") { plain s[:payment_count].to_s }
                if s[:refunded_count].to_i.positive?
                  p(class: "text-[11px] text-amber-600 mt-0.5") { plain "#{s[:refunded_count]} refund#{"s" if s[:refunded_count] > 1}" }
                end
              end
            else
              span(class: "text-gray-400 text-[12px]") { plain "0" }
            end
          end

          t.column("Last Payment") do |c|
            msisdn = c["merchant_customer_ref"]
            s      = stats[msisdn]
            ts     = s&.dig(:last_payment_at)
            if ts
              span(class: "text-[12.5px] text-gray-700") { plain fmt_date(ts) }
            else
              span(class: "text-gray-400 text-[12px]") { plain "—" }
            end
          end

          back_path = @back_path
          merchant_app_id = @merchant&.application_code

          t.actions do |c|
            if c["id"]
              path = merchant_app_id \
                ? merchant_customer_path(merchant_app_id, c["id"]) \
                : customer_path(c["id"])
              a(href: path, class: DROPDOWN_ITEM) do
                render UI::Icon.new(:eye, class: ICON_SM)
                plain "View"
              end
            end
          end
        end
      end

      VIA_FILTERS = [
        { key: nil,            label: "All" },
        { key: "payment_link", label: "Payment Link" },
        { key: "api",          label: "API" },
        { key: "invoice",      label: "Invoice" }
      ].freeze

      def toolbar
        div(class: "flex items-center gap-3 flex-wrap") do
          form(action: customers_path, method: "get") do
            input(type: "hidden", name: "via", value: @via) if @via.present?
            div(class: FILTER_SEARCH_WRAP) do
              span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
                render UI::Icon.new(:search, class: "w-full h-full")
              end
              input(type: "search", name: "q", value: @query,
                    placeholder: "Search by name, phone, email or ref…",
                    class: FILTER_SEARCH_INPUT)
            end
          end

          div(class: "flex items-center gap-1.5") do
            VIA_FILTERS.each do |f|
              active = @via == f[:key]
              a(
                href: customers_path(q: @query.presence, via: f[:key]),
                class: "inline-flex items-center px-2.5 h-7 rounded-lg text-[12px] font-medium " \
                       "transition-colors no-underline " \
                       "#{active ? 'bg-gray-900 text-white' : 'bg-gray-100 text-gray-600 hover:bg-gray-200'}"
              ) { plain f[:label] }
            end
          end
        end
      end

      def empty_msg
        @query.present? ? "No customers match your search." : "No customers yet."
      end
    end
  end
end
