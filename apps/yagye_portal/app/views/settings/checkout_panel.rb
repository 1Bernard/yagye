# frozen_string_literal: true

module Settings
  class CheckoutPanel < ApplicationComponent
    include UI::Theme

    METHODS = [
      { key: "mobile_money",  label: "Mobile Money",  icon: :smartphone,   desc: "MTN MoMo, Telecel Cash, AirtelTigo Money" },
      { key: "card",          label: "Card",           icon: :credit_card,  desc: "Visa, Mastercard, and local debit cards" },
      { key: "bank_transfer", label: "Bank Transfer",  icon: :bank,         desc: "Direct bank account transfers" }
    ].freeze

    def initialize(psp_connections: [], allowed_methods: nil, default_charge_bearer: "merchant",
                   escrow_enabled: false, escrow_auto_release_days: 7,
                   escrow_dispute_window_hours: 48, tier: 1)
      @psp_connections      = Array(psp_connections)
      @has_psps             = @psp_connections.any?
      @allowed_methods      = allowed_methods || %w[mobile_money card bank_transfer]
      @default_charge_bearer = default_charge_bearer.to_s.presence_in(%w[merchant customer]) || "merchant"
      @escrow_enabled              = escrow_enabled == true
      @escrow_auto_release_days    = escrow_auto_release_days.to_i.clamp(1, 90)
      @escrow_dispute_window_hours = escrow_dispute_window_hours.to_i.clamp(1, 720)
      @tier                 = tier.to_i
      @method_psps          = METHODS.each_with_object({}) do |m, h|
        h[m[:key]] = @psp_connections
          .select { |c| Array(c["enabled_methods"]).include?(m[:key]) }
          .map    { |c| c["provider_name"] || c["provider_code"]&.to_s&.titleize }
          .compact
      end
    end

    def view_template
      div(class: "flex flex-col gap-5") do
        methods_card
        fee_policy_card
        escrow_policy_card
        psp_panel if @has_psps
      end
    end

    private

    def methods_card
      has_disabled = METHODS.any? { |m| !@allowed_methods.include?(m[:key]) }

      div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
        div(class: "px-6 py-5 border-b border-gray-100") do
          p(class: TYPE_TITLE) { plain "Checkout Methods" }
          p(class: "#{TYPE_CAPTION} mt-[3px] leading-snug") do
            plain "Payment types visible to your customers at checkout. Enabled by Yagye based on your verification status."
          end
        end

        div(class: "divide-y divide-gray-50") do
          METHODS.each { |m| method_row(m) }
        end

        if has_disabled
          div(class: "px-6 py-3 bg-amber-50 border-t border-amber-100 flex items-start gap-2") do
            span(class: "text-amber-500 mt-[1px] flex-shrink-0 text-[13px]") { plain "ⓘ" }
            p(class: "text-[11px] text-amber-700 leading-snug") do
              if @tier >= 2
                plain "Your KYB application is under review. Additional payment methods will be enabled once Yagye approves your account. Need sandbox access in the meantime? Contact "
                a(href: "mailto:support@yagye.com", class: "font-semibold underline") { plain "Yagye support" }
                plain "."
              else
                plain "To enable additional payment methods, submit your "
                a(href: settings_path(tab: "verification"),
                  class: "font-semibold underline") { plain "KYB verification" }
                plain " or contact "
                a(href: "mailto:support@yagye.com", class: "font-semibold underline") { plain "Yagye support" }
                plain " for sandbox access."
              end
            end
          end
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

    def fee_policy_card
      div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
        div(class: "px-6 py-5 border-b border-gray-100") do
          p(class: TYPE_TITLE) { plain "Transaction fee default" }
          p(class: "#{TYPE_CAPTION} mt-[3px] leading-snug") do
            plain "Who absorbs Yagye's processing fee by default across all your payment links. " \
                  "You can override this per link when creating one."
          end
        end

        form(action: settings_fee_policy_path, method: "post") do
          input(type: "hidden", name: "_method", value: "patch")
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)

          div(class: "px-6 py-5") do
            div(class: "grid grid-cols-2 gap-3") do
              [
                ["merchant", "Merchant absorbs fee",
                 "You pay the processing fee. Customers see only the original amount."],
                ["customer", "Customer pays fee",
                 "The fee is added to the total. Customers see a breakdown at checkout."]
              ].each do |value, label, hint|
                div(class: "relative") do
                  input(
                    type:    "radio",
                    name:    "default_charge_bearer",
                    value:   value,
                    id:      "dcb_#{value}",
                    checked: @default_charge_bearer == value || nil,
                    class:   "peer sr-only"
                  )
                  label(
                    for:   "dcb_#{value}",
                    class: "block cursor-pointer border border-gray-100 rounded-xl px-4 py-3.5 h-full " \
                           "hover:border-gray-200 peer-checked:border-[#3D47F5] peer-checked:bg-[#3D47F5]/[0.03] " \
                           "transition-colors"
                  ) do
                    p(class: "text-[13px] font-semibold text-gray-800 leading-tight") { plain label }
                    p(class: "text-[11.5px] text-gray-400 mt-1 leading-snug") { plain hint }
                  end
                end
              end
            end
          end

          div(class: "px-6 py-4 bg-gray-50 border-t border-gray-100 flex justify-end") do
            render UI::Button.new(variant: :primary, type: "submit") do
              render UI::Icon.new(:check, class: ICON_SM)
              plain "Save fee default"
            end
          end
        end
      end
    end

    def escrow_policy_card
      div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
        div(class: "px-6 py-5 border-b border-gray-100") do
          div(class: "flex items-center justify-between gap-3") do
            div(class: "flex items-center gap-2") do
              p(class: TYPE_TITLE) { plain "Trust Hold" }
              span(class: "#{BADGE_XS} bg-violet-50 text-violet-600 font-semibold tracking-wide") { plain "NEW" }
            end
            if @escrow_enabled
              span(class: "#{BADGE_XS} #{STATUS_SUCCESS}") { plain "On" }
            else
              span(class: "#{BADGE_XS} #{STATUS_NEUTRAL}") { plain "Off" }
            end
          end
          p(class: "#{TYPE_CAPTION} mt-[5px] leading-snug") do
            plain "Hold buyer's payment in trust until they confirm receipt. " \
                  "Ideal for social commerce and goods delivery."
          end
        end

        form(action: settings_escrow_policy_path, method: "post") do
          input(type: "hidden", name: "_method", value: "patch")
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)

          div(class: "px-6 py-5 flex flex-col gap-5") do
            label(for: "escrow_enabled", class: "flex items-start gap-3 cursor-pointer group") do
              input(
                type:    "checkbox",
                name:    "escrow_enabled",
                value:   "1",
                id:      "escrow_enabled",
                checked: @escrow_enabled || nil,
                class:   "mt-[2px] w-4 h-4 rounded border-gray-300 accent-[#3D47F5] cursor-pointer flex-shrink-0"
              )
              div do
                p(class: "text-[13px] font-semibold text-gray-800 leading-tight group-hover:text-gray-900") do
                  plain "Enable trust hold"
                end
                p(class: "#{TYPE_CAPTION} mt-[2px] leading-snug") do
                  plain "Buyer must confirm receipt before merchant is paid."
                end
              end
            end

            div(class: "grid grid-cols-2 gap-3") do
              div do
                label(for: "escrow_auto_release_days", class: "block text-[12px] font-medium text-gray-600 mb-1.5") do
                  plain "Auto-release after (days)"
                end
                input(
                  type:  "number",
                  name:  "escrow_auto_release_days",
                  id:    "escrow_auto_release_days",
                  value: @escrow_auto_release_days,
                  min:   "1",
                  max:   "90",
                  class: "w-full border border-gray-200 rounded-lg px-3 py-2 text-[13px] text-gray-800 " \
                         "focus:outline-none focus:ring-2 focus:ring-[#3D47F5]/30 focus:border-[#3D47F5]"
                )
                p(class: "#{TYPE_CAPTION} mt-1") { plain "If the buyer takes no action. Max 90 days." }
              end

              div do
                label(for: "escrow_dispute_window_hours", class: "block text-[12px] font-medium text-gray-600 mb-1.5") do
                  plain "Dispute window (hours)"
                end
                input(
                  type:  "number",
                  name:  "escrow_dispute_window_hours",
                  id:    "escrow_dispute_window_hours",
                  value: @escrow_dispute_window_hours,
                  min:   "1",
                  max:   "720",
                  class: "w-full border border-gray-200 rounded-lg px-3 py-2 text-[13px] text-gray-800 " \
                         "focus:outline-none focus:ring-2 focus:ring-[#3D47F5]/30 focus:border-[#3D47F5]"
                )
                p(class: "#{TYPE_CAPTION} mt-1") { plain "How long buyers have to raise a dispute. Max 30 days." }
              end
            end
          end

          div(class: "px-6 py-4 bg-gray-50 border-t border-gray-100 flex justify-end") do
            render UI::Button.new(variant: :primary, type: "submit") do
              render UI::Icon.new(:check, class: ICON_SM)
              plain "Save trust hold settings"
            end
          end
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
            plain "Your "
            a(href: developers_providers_path,
              class: "underline text-gray-500 hover:text-gray-700") { plain "PSP connections" }
            plain " control how payments are processed behind the scenes. "
            plain "They are independent of which methods are displayed above — a method must be enabled here before customers can use it, regardless of PSP configuration."
          end
        end
      end
    end
  end
end
