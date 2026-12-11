# frozen_string_literal: true

module Shared
  class LiveModeGate < ApplicationComponent
    include UI::Theme

    LIVE_GREEN      = "#10B981"
    LIVE_GREEN_TINT = "rgba(16,185,129,0.08)"
    LIVE_GREEN_RING = "rgba(16,185,129,0.20)"

    FEATURES = {
      psp_providers: {
        icon:     :layers,
        title:    "PSP Providers — Live Mode Only",
        subtitle: "Connecting real payment providers requires Live mode. Switch to Live to manage PSP credentials and connections.",
        bullets:  [
          "Connect Paystack, Flutterwave, Stripe and more",
          "Automatic failover when a provider is unavailable",
          "Route by cost, success rate, or payment method"
        ],
        note: "Your test-mode simulator is always available in Test mode."
      },
      merchant_routing: {
        icon:     :swap,
        title:    "Payment Routing — Live Mode Only",
        subtitle: "Routing configurations control how live payments flow across your connected providers. Switch to Live mode to manage them.",
        bullets:  [
          "Route by amount, currency, or payment method",
          "Create primary and fallback provider chains",
          "Visual graph editor — no code required"
        ],
        note: "Routing rules only apply to live transactions."
      },
      reserves: {
        icon:     :lock,
        title:    "Rolling Reserves — Live Mode Only",
        subtitle: "Reserve holds and forecasts only apply to live settlements. Switch to Live mode to view your reserve activity.",
        bullets:  [
          "Real-time visibility into held, released, and drawn balances",
          "30-, 60-, and 90-day rolling release forecasts",
          "Per-transaction reserve hold breakdown and exports"
        ],
        note: "No reserve holds are created in Test mode."
      }
    }.freeze

    def initialize(feature:, live_enabled: false)
      @cfg         = FEATURES.fetch(feature)
      @live_enabled = live_enabled
    end

    def view_template
      div(style: "position: relative; min-height: 480px; border-radius: 16px") do
        blurred_backdrop
        gate_card
      end
    end

    private

    def blurred_backdrop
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
    # Locals capture ivars/constants before the block so instance_exec on UI::Modal stays clean.
    def gate_card
      cfg          = @cfg
      live_enabled = @live_enabled
      green        = LIVE_GREEN
      tint         = LIVE_GREEN_TINT
      ring         = LIVE_GREEN_RING
      mode_path    = portal_mode_path
      csrf_token   = form_authenticity_token

      div(class: "absolute inset-0 flex items-center justify-center p-6 z-10",
          style: "background: rgba(249,250,251,0.05)") do
        render UI::Modal.new(size: :xs, panel_only: true) do
          div(class: "p-8 text-center") do
            # Icon badge
            div(class: "w-[52px] h-[52px] rounded-[14px] flex items-center justify-center mx-auto mb-5",
                style: "background: #{tint}; border: 1px solid #{ring}") do
              span(class: "flex w-[22px] h-[22px]", style: "color: #{green}") do
                render UI::Icon.new(cfg[:icon], class: "w-full h-full")
              end
            end

            # "LIVE MODE REQUIRED" pill
            div(class: "inline-flex items-center gap-[5px] rounded-full px-[10px] py-[3px] mb-[14px]",
                style: "background: #{tint}; border: 1px solid #{ring}") do
              div(class: "w-[6px] h-[6px] rounded-full flex-shrink-0", style: "background: #{green}")
              span(class: "text-[11px] font-semibold tracking-[0.03em]", style: "color: #059669") do
                plain "LIVE MODE REQUIRED"
              end
            end

            h2(class: "text-[17px] font-bold text-gray-900 tracking-tight mb-2") { plain cfg[:title] }
            p(class: "text-[13.5px] text-gray-500 leading-relaxed mb-6") { plain cfg[:subtitle] }

            # Bullets list
            div(class: "text-left mb-7 flex flex-col gap-2.5") do
              cfg[:bullets].each do |bullet|
                div(class: "flex items-start gap-2.5") do
                  div(class: "w-[18px] h-[18px] rounded-full flex items-center justify-center flex-shrink-0 mt-[1px]",
                      style: "background: #{tint}") do
                    span(class: "flex w-[10px] h-[10px]", style: "color: #{green}") do
                      render UI::Icon.new(:check, class: "w-full h-full")
                    end
                  end
                  span(class: "text-[13px] text-gray-700 leading-relaxed") { plain bullet }
                end
              end
            end

            if live_enabled
              # Switch CTA — only shown when ops has actually granted live mode
              form(action: mode_path, method: :post, class: "mb-2.5") do
                input(type: :hidden, name: "_method", value: "patch")
                input(type: :hidden, name: "authenticity_token", value: csrf_token)
                input(type: :hidden, name: "mode", value: "live")
                button(type: :submit,
                       class: "block w-full font-semibold text-[13.5px] text-white rounded-xl px-5 py-3 " \
                              "border-0 cursor-pointer transition-opacity hover:opacity-90",
                       style: "background: #{green}") do
                  plain "Switch to Live Mode  →"
                end
              end
              p(class: "text-[12px] text-gray-400") { plain cfg[:note] }
            else
              # Pending state — live mode not yet granted by ops
              div(class: "flex items-center justify-center gap-2 bg-amber-50 border border-amber-200 " \
                         "rounded-xl px-5 py-3 mb-2.5") do
                span(class: "flex w-4 h-4 text-amber-600 flex-shrink-0") do
                  render UI::Icon.new(:clock, class: "w-full h-full")
                end
                span(class: "text-[13.5px] font-semibold text-amber-800") do
                  plain "Live activation pending"
                end
              end
              p(class: "text-[12px] text-gray-400 leading-relaxed") do
                plain "The Yagye compliance team will notify you by email once your account is activated for live payments."
              end
            end
          end
        end
      end
    end
  end
end
