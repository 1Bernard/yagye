# frozen_string_literal: true

module Shared
  class KybFeatureGate < ApplicationComponent
    include UI::Theme

    FEATURES = {
      psp_providers: {
        icon:     :layers,
        title:    "Unlock PSP Providers",
        subtitle: "Connect external payment processors and route each transaction to the best provider automatically.",
        benefits: [
          "Connect Paystack, Flutterwave, Stripe and more",
          "Automatic failover when a provider is unavailable",
          "Route by cost, success rate, or payment method"
        ]
      },
      merchant_routing: {
        icon:     :swap,
        title:    "Unlock Payment Routing",
        subtitle: "Build custom rules to control exactly how payments flow across your connected providers.",
        benefits: [
          "Route by amount, currency, or payment method",
          "Create primary and fallback provider chains",
          "Visual graph editor — no code required"
        ]
      },
      reserves: {
        icon:     :lock,
        title:    "Unlock Rolling Reserves",
        subtitle: "Track settlement reserve holds, release schedules, and 90-day cashflow forecasts once your live account is active.",
        benefits: [
          "Real-time visibility into held, released, and drawn reserve balances",
          "30-, 60-, and 90-day rolling release forecasts for cashflow planning",
          "Per-transaction reserve hold breakdown and CSV/Excel exports"
        ]
      }
    }.freeze

    def initialize(feature:, kyb_submitted: false)
      @cfg           = FEATURES.fetch(feature)
      @kyb_submitted = kyb_submitted
    end

    def view_template
      div(style: "position: relative; min-height: 480px; border-radius: 16px") do
        blurred_backdrop
        gate_card
      end
    end

    private

    def blurred_backdrop
      # Normal flow so it defines the outer container's height.
      # min-height + flex-column so the table stretches to fill the full 480px.
      div(style: "filter: blur(3px); opacity: 1.0; pointer-events: none; user-select: none; " \
                 "min-height: 480px; display: flex; flex-direction: column; gap: 12px; padding: 20px") do
        div(style: "display: grid; grid-template-columns: repeat(4, 1fr); gap: 12px") do
          4.times do
            div(style: "background: white; border: 1px solid #F3F4F6; border-radius: 16px; padding: 20px") do
              div(style: "width: 48px; height: 10px; background: #E5E7EB; border-radius: 4px; margin-bottom: 8px")
              div(style: "width: 32px; height: 20px; background: #D1D5DB; border-radius: 4px; margin-bottom: 6px")
              div(style: "width: 80px; height: 8px; background: #E5E7EB; border-radius: 4px")
            end
          end
        end

        div(style: "background: white; border: 1px solid #F3F4F6; border-radius: 16px; overflow: hidden; flex: 1") do
          div(style: "padding: 14px 20px; border-bottom: 1px solid #F3F4F6; background: #FAFAFA") do
            div(style: "display: grid; grid-template-columns: 60px 1fr 80px 100px 80px 40px; gap: 16px") do
              6.times { div(style: "height: 8px; background: #E5E7EB; border-radius: 4px") }
            end
          end
          6.times do
            div(style: "padding: 18px 20px; border-bottom: 1px solid #F9FAFB") do
              div(style: "display: grid; grid-template-columns: 60px 1fr 80px 100px 80px 40px; gap: 16px; align-items: center") do
                div(style: "height: 10px; background: #F3F4F6; border-radius: 4px")
                div do
                  div(style: "height: 10px; background: #E5E7EB; border-radius: 4px; width: 120px; margin-bottom: 6px")
                  div(style: "height: 8px; background: #F3F4F6; border-radius: 4px; width: 80px")
                end
                div(style: "height: 20px; background: #DCFCE7; border-radius: 20px; width: 60px")
                div(style: "display: flex; gap: 4px") do
                  div(style: "height: 20px; background: #E5E7EB; border-radius: 20px; width: 44px")
                  div(style: "height: 20px; background: #E5E7EB; border-radius: 20px; width: 44px")
                end
                div(style: "height: 20px; background: #DCFCE7; border-radius: 20px; width: 54px")
                div(style: "height: 20px; background: #F3F4F6; border-radius: 50%; width: 20px")
              end
            end
          end
        end
      end
    end

    # Renders the centered lock card using UI::Modal's panel styling.
    # Locals capture ivars before the block so instance_exec on UI::Modal stays clean.
    def gate_card
      cfg           = @cfg
      kyb_submitted = @kyb_submitted
      brand         = BRAND
      tint          = TINT_BRAND

      div(class: "absolute inset-0 flex items-center justify-center p-6 z-10",
          style: "background: rgba(249,250,251,0.05)") do
        render UI::Modal.new(size: :xs, panel_only: true) do
          div(class: "p-8 text-center") do
            # Icon badge
            div(class: "w-[52px] h-[52px] rounded-[14px] flex items-center justify-center mx-auto mb-5",
                style: "background: #{tint}; border: 1px solid rgba(61,71,245,0.15)") do
              span(class: "flex w-[22px] h-[22px]", style: "color: #{brand}") do
                render UI::Icon.new(cfg[:icon], class: "w-full h-full")
              end
            end

            h2(class: "text-[17px] font-bold text-gray-900 tracking-tight mb-2") { plain cfg[:title] }
            p(class: "text-[13.5px] text-gray-500 leading-relaxed mb-6") { plain cfg[:subtitle] }

            # Benefits list
            div(class: "text-left mb-7 flex flex-col gap-2.5") do
              cfg[:benefits].each do |benefit|
                div(class: "flex items-start gap-2.5") do
                  div(class: "w-[18px] h-[18px] rounded-full flex items-center justify-center flex-shrink-0 mt-[1px]",
                      style: "background: #{tint}") do
                    span(class: "flex w-[10px] h-[10px]", style: "color: #{brand}") do
                      render UI::Icon.new(:check, class: "w-full h-full")
                    end
                  end
                  span(class: "text-[13px] text-gray-700 leading-relaxed") { plain benefit }
                end
              end
            end

            if kyb_submitted
              div(class: "flex items-center justify-center gap-2 bg-amber-50 border border-amber-200 " \
                         "rounded-xl px-5 py-3 mb-2.5") do
                span(class: "flex w-4 h-4 text-amber-600 flex-shrink-0") do
                  render UI::Icon.new(:clock, class: "w-full h-full")
                end
                span(class: "text-[13.5px] font-semibold text-amber-800") do
                  plain "Application submitted — under review"
                end
              end
              p(class: "text-[12px] text-gray-400") { plain "Expect a response within 1–2 business days" }
            else
              a(href: verify_path,
                class: "block font-semibold text-[13.5px] text-white rounded-xl px-5 py-3 " \
                       "no-underline mb-2.5 transition-opacity hover:opacity-90",
                style: "background: #{brand}") do
                plain "Complete KYB Application  →"
              end
              p(class: "text-[12px] text-gray-400") { plain "Usually reviewed within 1–2 business days" }
            end
          end
        end
      end
    end
  end
end
