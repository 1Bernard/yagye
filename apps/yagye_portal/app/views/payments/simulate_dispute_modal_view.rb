# frozen_string_literal: true

module Payments
  class SimulateDisputeModalView < ApplicationComponent
    include UI::Theme

    REASONS = [
      ["Fraud / unauthorised transaction", "fraud"],
      ["Duplicate charge",                 "duplicate"],
      ["Item not received",                "not_received"],
      ["Unrecognised transaction",         "unrecognised"]
    ].freeze

    def initialize(payment:)
      @payment = payment
    end

    def view_template
      turbo_frame(id: "modal-frame") do
        div(class: MODAL_HEAD) do
          div do
            h2(class: TEXT_H2) { plain "Simulate dispute" }
            p(class: "#{TYPE_CAPTION} mt-0.5") do
              plain "Raises a simulated chargeback on this test payment."
            end
          end
          button(type: "button", class: XBTN, data: { action: "click->modal#close" }) do
            render UI::Icon.new(:x, class: ICON_SM)
          end
        end

        form(action: simulate_dispute_payment_path(@payment), method: "post",
             data: { turbo_frame: "_top" }) do
          div(class: MODAL_BODY) do
            div(class: "flex flex-col gap-4") do
              div(class: "#{SURFACE_CARD} rounded-xl px-4 py-3 flex items-start gap-2.5 bg-amber-50 border border-amber-100") do
                span(class: "flex w-[14px] h-[14px] flex-shrink-0 text-amber-500 mt-[1px]") do
                  render UI::Icon.new(:alert_triangle, class: "w-full h-full")
                end
                p(class: "text-[12px] text-amber-700 leading-snug") do
                  plain "Simulates a chargeback on this test payment. The payment will transition to "
                  span(class: "font-semibold font-mono") { plain "disputed" }
                  plain " so you can test your dispute handling flow. No real money is involved."
                end
              end

              div do
                label(class: "#{TEXT_LABEL} block mb-1.5", for: "dispute_reason") { plain "Dispute reason" }
                select(id: "dispute_reason", name: "reason", class: SELECT_FIELD) do
                  REASONS.each do |label, value|
                    option(value: value) { plain label }
                  end
                end
              end

              div(class: "grid grid-cols-2 gap-[1px] bg-gray-100 rounded-xl overflow-hidden") do
                div(class: "bg-white px-4 py-3") do
                  p(class: TYPE_CAPTION) { plain "Payment" }
                  p(class: "text-[12.5px] font-mono font-medium text-gray-800 mt-0.5 truncate") do
                    plain @payment.reference.presence || @payment.core_payment_id&.first(16) || "—"
                  end
                end
                div(class: "bg-white px-4 py-3") do
                  p(class: TYPE_CAPTION) { plain "Disputed amount" }
                  p(class: "text-[12.5px] font-semibold text-gray-900 mt-0.5") do
                    plain @payment.formatted_amount
                  end
                end
              end
            end
          end

          div(class: MODAL_FOOT) do
            input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
            render UI::Button.new(:secondary, type: "button",
                                   data: { action: "click->modal#close" }) { plain "Cancel" }
            button(type: "submit", class: "#{BTN_SECONDARY} border-amber-300 text-amber-700 hover:bg-amber-50") do
              render UI::Icon.new(:flag, class: ICON_SM)
              plain "Raise dispute"
            end
          end
        end
      end
    end
  end
end
