# frozen_string_literal: true

module Account
  module PayoutRecipients
    class DisableModalView < ApplicationComponent
      include UI::Theme

      def initialize(recipient_id:, recipient_name:, kind: "mobile_money")
        @recipient_id   = recipient_id
        @recipient_name = recipient_name
        @kind           = kind
      end

      def view_template
        turbo_frame(id: "modal-frame") do
          div(class: MODAL_HEAD) do
            div do
              h2(class: TEXT_H2) { plain "Disable recipient" }
              p(class: "#{TYPE_CAPTION} mt-0.5") { plain "Temporarily pause disbursements to this recipient." }
            end
            button(type: "button", class: XBTN,
                   data: { action: "click->modal#close" }) do
              render UI::Icon.new(:x, class: ICON_SM)
            end
          end

          form(action: disable_payout_recipient_path(@recipient_id), method: "post",
               data: { turbo_frame: "_top" }) do
            div(class: MODAL_BODY) do
              # Recipient identity row
              div(class: "flex items-center gap-3 p-4 bg-gray-50 rounded-xl border border-gray-100 mb-5") do
                div(class: "w-9 h-9 rounded-[10px] flex items-center justify-center flex-shrink-0",
                    style: "background:#{TINT_BRAND};border:1px solid rgba(61,71,245,0.14)") do
                  icon = @kind == "bank" ? :bank : :smartphone
                  span(class: "flex w-[15px] h-[15px]", style: "color:#{BRAND}") do
                    render UI::Icon.new(icon, class: "w-full h-full")
                  end
                end
                div do
                  p(class: "text-[13px] font-semibold text-gray-800 leading-tight") { plain @recipient_name }
                  p(class: TYPE_CAPTION) { plain @kind == "bank" ? "Bank account" : "Mobile Money" }
                end
              end

              # Amber warning callout
              div(class: "flex gap-3 p-4 rounded-xl border mb-5",
                  style: "background:rgba(217,119,6,0.05);border-color:rgba(217,119,6,0.2)") do
                span(class: "flex w-[15px] h-[15px] mt-[1px] flex-shrink-0", style: "color:#{AMBER}") do
                  render UI::Icon.new(:info_circle, class: "w-full h-full")
                end
                div(class: "text-[13px] leading-relaxed", style: "color:#{AMBER_DARK}") do
                  p(class: "font-semibold mb-1") { plain "While disabled:" }
                  ul(class: "space-y-1 pl-3 list-disc") do
                    li { plain "No new disbursements can be sent to #{@recipient_name}." }
                    li { plain "Transfers already in-flight will still complete normally." }
                    li { plain "The recipient's account details are preserved." }
                  end
                end
              end

              p(class: TYPE_CAPTION) { plain "You can re-enable this recipient at any time from the Payout Recipients list." }
            end

            div(class: MODAL_FOOT) do
              input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
              button(type: "button", class: BTN_SECONDARY,
                     data: { action: "click->modal#close" }) { plain "Cancel" }
              button(type: "submit", class: BTN_DANGER) do
                render UI::Icon.new(:eye_off, class: ICON_SM)
                plain "Disable recipient"
              end
            end
          end
        end
      end
    end
  end
end
