# frozen_string_literal: true

module Settings
  class CheckoutPanel < ApplicationComponent
    include UI::Theme

    METHODS = [
      { key: "mobile_money",  label: "Mobile Money",  icon: :smartphone,   desc: "MTN MoMo, Telecel Cash, AirtelTigo Money" },
      { key: "card",          label: "Card",           icon: :credit_card,  desc: "Visa, Mastercard, and local debit cards" },
      { key: "bank_transfer", label: "Bank Transfer",  icon: :bank,         desc: "Direct bank account transfers" }
    ].freeze

    def initialize(psp_connections: [], allowed_methods: nil)
      @psp_connections = Array(psp_connections)
      @has_psps        = @psp_connections.any?
      @allowed_methods = allowed_methods || %w[mobile_money card bank_transfer]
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
        psp_panel if @has_psps
      end
    end

    private

    def methods_card
      div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
        div(class: "px-6 py-5 border-b border-gray-100") do
          p(class: TYPE_TITLE) { plain "Checkout Methods" }
        end

        div(class: "divide-y divide-gray-50") do
          METHODS.each { |m| method_row(m) }
        end
      end
    end

    def method_row(m)
      psps = @method_psps[m[:key]]

      div(class: "flex items-center gap-3 px-6 py-4") do
        span(class: "flex w-[14px] h-[14px] flex-shrink-0 text-gray-400 mt-[1px]") do
          render UI::Icon.new(m[:icon], class: "w-full h-full")
        end

        div(class: "flex-1 min-w-0") do
          p(class: "text-[13px] font-semibold text-gray-800 leading-tight") { plain m[:label] }
          p(class: "text-[11px] text-gray-400 leading-tight mt-[2px]") { plain m[:desc] }

          if @has_psps
            div(class: "flex items-center gap-1.5 mt-[5px]") do
              if psps.any?
                span(class: "flex w-[9px] h-[9px] text-green-500 flex-shrink-0") do
                  render UI::Icon.new(:check_circle, class: "w-full h-full")
                end
                span(class: "text-[10.5px] text-gray-500") { plain "Routed via #{psps.join(', ')}" }
              else
                span(class: "flex w-[9px] h-[9px] text-gray-300 flex-shrink-0") do
                  render UI::Icon.new(:building, class: "w-full h-full")
                end
                span(class: "text-[10.5px] text-gray-400") { plain "Yagye platform" }
              end
            end
          else
            div(class: "flex items-center gap-1.5 mt-[5px]") do
              span(class: "flex w-[9px] h-[9px] text-gray-300 flex-shrink-0") do
                render UI::Icon.new(:building, class: "w-full h-full")
              end
              span(class: "text-[10.5px] text-gray-400") { plain "Yagye platform" }
            end
          end
        end

        if @allowed_methods.include?(m[:key])
          span(class: "#{BADGE_XS} #{STATUS_SUCCESS} flex-shrink-0") { plain "Enabled" }
        else
          span(class: "#{BADGE_XS} #{STATUS_NEUTRAL} flex-shrink-0") { plain "Disabled" }
        end
      end
    end

    def psp_panel
      div(class: "bg-white border border-gray-100 rounded-2xl px-6 py-4 flex items-start gap-3") do
        span(class: "flex w-[14px] h-[14px] flex-shrink-0 text-gray-400 mt-[1px]") do
          render UI::Icon.new(:layers, class: "w-full h-full")
        end
        div do
          p(class: "text-[12.5px] font-semibold text-gray-700") { plain "PSP routing is configured separately" }
          p(class: "#{TYPE_CAPTION} mt-[3px] leading-snug") do
            plain "Which PSP processes each payment is set in "
            a(href: developers_providers_path,
              class: "underline text-gray-500 hover:text-gray-700") { plain "PSP Providers" }
            plain ". Routing decisions are made automatically by Yagye."
          end
        end
      end
    end
  end
end
