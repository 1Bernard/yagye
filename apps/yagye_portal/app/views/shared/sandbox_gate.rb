# frozen_string_literal: true

module Shared
  class SandboxGate < ApplicationComponent
    include UI::Theme

    SANDBOX_BLUE      = "#6366F1"
    SANDBOX_BLUE_TINT = "rgba(99,102,241,0.08)"
    SANDBOX_BLUE_RING = "rgba(99,102,241,0.20)"

    FEATURES = {
      psp_providers: {
        icon:     :layers,
        title:    "PSP Providers — Sandbox Required",
        subtitle: "Connecting real PSP sandbox credentials requires sandbox access. Contact the Yagye team to enable it after your KYB is approved.",
        bullets:  [
          "Add your Paystack test keys, MTN MoMo sandbox, or Stripe test credentials",
          "Route test transactions through real provider sandbox environments",
          "Validate your integration before going live"
        ],
        note: "Sandbox access is enabled by the Yagye compliance team after KYB approval."
      }
    }.freeze

    def initialize(feature:)
      @cfg = FEATURES.fetch(feature)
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
                div(style: "height: 20px; background: #EEF2FF; border-radius: 20px; width: 60px")
                div(style: "display: flex; gap: 4px") do
                  div(style: "height: 20px; background: #E5E7EB; border-radius: 20px; width: 44px")
                  div(style: "height: 20px; background: #E5E7EB; border-radius: 20px; width: 44px")
                end
                div(style: "height: 20px; background: #EEF2FF; border-radius: 20px; width: 54px")
                div(style: "height: 20px; background: #F3F4F6; border-radius: 50%; width: 20px")
              end
            end
          end
        end
      end
    end

    def gate_card
      cfg  = @cfg
      blue = SANDBOX_BLUE
      tint = SANDBOX_BLUE_TINT
      ring = SANDBOX_BLUE_RING

      div(class: "absolute inset-0 flex items-center justify-center p-6 z-10",
          style: "background: rgba(249,250,251,0.05)") do
        render UI::Modal.new(size: :xs, panel_only: true) do
          div(class: "p-8 text-center") do
            div(class: "w-[52px] h-[52px] rounded-[14px] flex items-center justify-center mx-auto mb-5",
                style: "background: #{tint}; border: 1px solid #{ring}") do
              span(class: "flex w-[22px] h-[22px]", style: "color: #{blue}") do
                render UI::Icon.new(cfg[:icon], class: "w-full h-full")
              end
            end

            div(class: "inline-flex items-center gap-[5px] rounded-full px-[10px] py-[3px] mb-[14px]",
                style: "background: #{tint}; border: 1px solid #{ring}") do
              div(class: "w-[6px] h-[6px] rounded-full flex-shrink-0", style: "background: #{blue}")
              span(class: "text-[11px] font-semibold tracking-[0.03em]", style: "color: #4338CA") do
                plain "PSP SANDBOX REQUIRED"
              end
            end

            h2(class: "text-[17px] font-bold text-gray-900 tracking-tight mb-2") { plain cfg[:title] }
            p(class: "text-[13.5px] text-gray-500 leading-relaxed mb-6") { plain cfg[:subtitle] }

            div(class: "text-left mb-7 flex flex-col gap-2.5") do
              cfg[:bullets].each do |bullet|
                div(class: "flex items-start gap-2.5") do
                  div(class: "w-[18px] h-[18px] rounded-full flex items-center justify-center flex-shrink-0 mt-[1px]",
                      style: "background: #{tint}") do
                    span(class: "flex w-[10px] h-[10px]", style: "color: #{blue}") do
                      render UI::Icon.new(:check, class: "w-full h-full")
                    end
                  end
                  span(class: "text-[13px] text-gray-700 leading-relaxed") { plain bullet }
                end
              end
            end

            p(class: "text-[12px] text-gray-400 leading-relaxed") { plain cfg[:note] }
          end
        end
      end
    end
  end
end
