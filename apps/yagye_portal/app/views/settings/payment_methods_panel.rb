# frozen_string_literal: true

module Settings
  class PaymentMethodsPanel < ApplicationComponent
    include UI::Theme

    METHODS = [
      { key: "mobile_money",  label: "Mobile Money",  icon: :smartphone,  desc: "MTN MoMo, Telecel Cash, AirtelTigo Money" },
      { key: "card",          label: "Card",          icon: :credit_card,  desc: "Visa, Mastercard, and local debit cards" },
      { key: "bank_transfer", label: "Bank Transfer", icon: :bank,         desc: "Direct bank account transfers" }
    ].freeze

    def initialize(allowed_methods: nil, psp_connections: [])
      @allowed         = Array(allowed_methods).presence || %w[mobile_money card bank_transfer]
      @psp_connections = Array(psp_connections)
      @has_psps        = @psp_connections.any?
      # Map each method key → list of PSP names that actively cover it.
      @method_psps     = METHODS.each_with_object({}) do |m, h|
        h[m[:key]] = @psp_connections
          .select { |c| Array(c["enabled_methods"]).include?(m[:key]) }
          .map    { |c| c["provider_name"] || c["provider_code"]&.to_s&.titleize }
          .compact
      end
    end

    def view_template
      div(class: "flex flex-col gap-5") do
        methods_card
        psp_context_card if @has_psps
      end
    end

    private

    def methods_card
      div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
        div(class: "px-6 py-5 border-b border-gray-100") do
          p(class: TYPE_TITLE) { plain "Payment Methods" }
          p(class: "#{TYPE_CAPTION} mt-[3px]") do
            plain "Default payment methods for API-created checkout sessions. Overridden per payment link."
          end
        end

        form(action: settings_payment_methods_path, method: "post") do
          input(type: "hidden", name: "_method",            value: "patch")
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)

          div(class: "divide-y divide-gray-50") do
            METHODS.each { |m| method_row(m) }
          end

          div(class: "px-6 py-4 bg-gray-50 border-t border-gray-100 flex items-center justify-between gap-4") do
            p(class: TYPE_CAPTION) { plain "At least one method must remain enabled." }
            render UI::Button.new(variant: :primary, type: "submit") { plain "Save changes" }
          end
        end
      end
    end

    def method_row(m)
      enabled  = @allowed.include?(m[:key])
      psps     = @method_psps[m[:key]]
      # Warn when a PSP is configured for this method but the merchant hid it.
      mismatch = @has_psps && psps.any? && !enabled

      div(class: "flex items-center gap-2.5 px-6 py-3.5 hover:bg-gray-50 transition-colors") do
        input(type: "checkbox",
              name:  "allowed_methods[]",
              value: m[:key],
              id:    "method_#{m[:key]}",
              class: "w-[14px] h-[14px] rounded flex-shrink-0 cursor-pointer mt-[1px] self-start",
              style: "accent-color:#{BRAND}",
              **(enabled ? { checked: true } : {}))

        div(class: "flex-1 min-w-0") do
          label(for: "method_#{m[:key]}",
                class: "block text-[13px] font-semibold text-gray-800 cursor-pointer leading-tight") do
            plain m[:label]
          end
          p(class: "text-[11px] text-gray-400 leading-tight mt-[2px]") { plain m[:desc] }

          # PSP coverage line — only shown when the merchant has external PSP connections.
          if @has_psps
            div(class: "flex items-center gap-1.5 mt-[5px]") do
              if psps.any?
                span(class: "flex w-[9px] h-[9px] text-green-500 flex-shrink-0") do
                  render UI::Icon.new(:check_circle, class: "w-full h-full")
                end
                span(class: "text-[10.5px] text-gray-500") do
                  plain "Routed via #{psps.join(', ')}"
                end
              else
                span(class: "flex w-[9px] h-[9px] text-gray-300 flex-shrink-0") do
                  render UI::Icon.new(:building, class: "w-full h-full")
                end
                span(class: "text-[10.5px] text-gray-400") { plain "Yagye platform" }
              end
            end
          end

          # Mismatch warning: a connected PSP handles this method but the merchant disabled it.
          if mismatch
            div(class: "flex items-center gap-1.5 mt-[4px]") do
              span(class: "flex w-[9px] h-[9px] text-amber-500 flex-shrink-0") do
                render UI::Icon.new(:warning, class: "w-full h-full")
              end
              span(class: "text-[10.5px] text-amber-600") do
                plain "#{psps.join(', ')} #{psps.size == 1 ? 'is' : 'are'} connected but this method is hidden from checkout."
              end
            end
          end
        end
      end
    end

    # Shown only when the merchant has active PSP connections — links back to the
    # PSP Providers page so they understand routing is configured separately.
    def psp_context_card
      div(class: "bg-white border border-gray-100 rounded-2xl px-6 py-4 flex items-start gap-3") do
        span(class: "flex w-[14px] h-[14px] flex-shrink-0 text-gray-400 mt-[1px]") do
          render UI::Icon.new(:layers, class: "w-full h-full")
        end
        div do
          p(class: "text-[12.5px] font-semibold text-gray-700") { plain "PSP routing is configured separately" }
          p(class: "#{TYPE_CAPTION} mt-[3px] leading-snug") do
            plain "The toggles above control what customers see at checkout. Which PSP processes each payment is set in "
            a(href: developers_providers_path,
              class: "underline text-gray-500 hover:text-gray-700") { plain "PSP Providers" }
            plain "."
          end
        end
      end
    end
  end
end
