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
      div(style: "position: relative; min-height: 480px; overflow: hidden; border-radius: 16px") do
        blurred_backdrop
        gate_modal
      end
    end

    private

    def style_tag
      style { plain ".kyb-gate-cta:hover { opacity: 0.88; }" }
    end

    def blurred_backdrop
      div(style: "filter: blur(6px); opacity: 0.35; pointer-events: none; user-select: none") do
        div(style: "display: grid; grid-template-columns: repeat(4, 1fr); gap: 12px; margin-bottom: 16px") do
          4.times do
            div(style: "background: white; border: 1px solid #F3F4F6; border-radius: 16px; padding: 20px") do
              div(style: "width: 48px; height: 10px; background: #E5E7EB; border-radius: 4px; margin-bottom: 8px")
              div(style: "width: 32px; height: 20px; background: #D1D5DB; border-radius: 4px; margin-bottom: 6px")
              div(style: "width: 80px; height: 8px; background: #E5E7EB; border-radius: 4px")
            end
          end
        end

        div(style: "background: white; border: 1px solid #F3F4F6; border-radius: 16px; overflow: hidden") do
          div(style: "padding: 14px 20px; border-bottom: 1px solid #F3F4F6; background: #FAFAFA") do
            div(style: "display: grid; grid-template-columns: 60px 1fr 80px 100px 80px 40px; gap: 16px") do
              6.times { div(style: "height: 8px; background: #E5E7EB; border-radius: 4px") }
            end
          end
          3.times do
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

    def gate_modal
      style_tag

      div(style: "position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; " \
                 "padding: 24px; z-index: 10; background: rgba(249,250,251,0.55)") do
        div(style: "background: white; border: 1px solid #E5E7EB; border-radius: 20px; padding: 32px; " \
                   "max-width: 400px; width: 100%; text-align: center; " \
                   "box-shadow: 0 20px 60px rgba(0,0,0,0.08), 0 4px 16px rgba(0,0,0,0.04)") do
          div(style: "width: 52px; height: 52px; border-radius: 14px; " \
                     "background: rgba(61,71,245,0.08); border: 1px solid rgba(61,71,245,0.15); " \
                     "display: flex; align-items: center; justify-content: center; margin: 0 auto 20px") do
            span(style: "display: flex; width: 22px; height: 22px; color: #{BRAND}") do
              render UI::Icon.new(@cfg[:icon], class: "w-full h-full")
            end
          end

          h2(style: "font-size: 17px; font-weight: 700; color: #111827; " \
                    "letter-spacing: -0.01em; margin-bottom: 8px") do
            plain @cfg[:title]
          end

          p(style: "font-size: 13.5px; color: #6B7280; line-height: 1.6; margin-bottom: 24px") do
            plain @cfg[:subtitle]
          end

          div(style: "text-align: left; margin-bottom: 28px; display: flex; flex-direction: column; gap: 10px") do
            @cfg[:benefits].each do |benefit|
              div(style: "display: flex; align-items: flex-start; gap: 10px") do
                div(style: "width: 18px; height: 18px; border-radius: 50%; " \
                           "background: rgba(61,71,245,0.10); " \
                           "display: flex; align-items: center; justify-content: center; " \
                           "flex-shrink: 0; margin-top: 1px") do
                  span(style: "display: flex; width: 10px; height: 10px; color: #{BRAND}") do
                    render UI::Icon.new(:check, class: "w-full h-full")
                  end
                end
                span(style: "font-size: 13px; color: #374151; line-height: 1.5") { plain benefit }
              end
            end
          end

          if @kyb_submitted
            div(style: "display: flex; align-items: center; justify-content: center; gap: 8px; " \
                       "background: #FFFBEB; border: 1px solid #FDE68A; border-radius: 10px; " \
                       "padding: 12px 20px; margin-bottom: 10px") do
              span(style: "display: flex; width: 16px; height: 16px; color: #D97706; flex-shrink: 0") do
                render UI::Icon.new(:clock, class: "w-full h-full")
              end
              span(style: "font-size: 13.5px; font-weight: 600; color: #92400E") do
                plain "Application submitted — under review"
              end
            end
            p(style: "font-size: 12px; color: #9CA3AF") do
              plain "Expect a response within 1–2 business days"
            end
          else
            a(href: verify_path,
              class: "kyb-gate-cta",
              style: "display: block; background: #{BRAND}; color: white; font-weight: 600; " \
                     "font-size: 13.5px; border-radius: 10px; padding: 12px 20px; " \
                     "text-decoration: none; margin-bottom: 10px") do
              plain "Complete KYB Application  →"
            end
            p(style: "font-size: 12px; color: #9CA3AF") do
              plain "Usually reviewed within 1–2 business days"
            end
          end
        end
      end
    end
  end
end
