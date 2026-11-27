# frozen_string_literal: true

module Payments
  module PayoutRequests
    class NewView < ApplicationComponent
      include UI::Theme

      def initialize(unsettled_amount: 0, unsettled_currency: "GHS", in_drawer: true)
        @unsettled_amount   = unsettled_amount.to_i
        @unsettled_currency = unsettled_currency
        @in_drawer          = in_drawer
      end

      def view_template
        if @in_drawer
          drawer_layout
        else
          render Layout::Shell.new(
            active_nav:  :payouts,
            title:       "Request Early Payout",
            breadcrumbs: [
              { label: "Payouts", href: payouts_path },
              { label: "Request Early Payout" }
            ]
          ) do
            div(class: "max-w-xl mx-auto") do
              div(class: "#{SURFACE_CARD} overflow-hidden flex flex-col") do
                drawer_contents(standalone: true)
              end
            end
          end
        end
      end

      private

      def drawer_layout
        turbo_frame_tag "drawer-frame", class: "flex flex-col h-full overflow-hidden" do
          drawer_contents(standalone: false)
        end
      end

      def drawer_contents(standalone: false)
        render UI::Drawer::Header.new(
          title:        "Request early payout",
          subtitle:     "Our ops team reviews requests within 1 business day.",
          category:     "Payouts",
          icon:         :wallet,
          palette:      "brand",
          close_action: standalone ? nil : "click->drawer#close"
        )

        form(action: payout_requests_path, method: "post",
             id: "payout-request-form",
             class: "flex-1 overflow-y-auto",
             data: { turbo_frame: "_top" }) do
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)

          # Available balance summary section
          render UI::Drawer::Section.new(
            title:   "Available unsettled balance",
            icon:    :wallet,
            palette: "green",
            border:  true
          ) do
            div(class: "rounded-xl p-4",
                style: "background:#{SURFACE};border:1px solid #{BORDER}") do
              div(class: "flex items-center justify-between gap-2 mb-1.5") do
                span(class: "text-[12px] font-medium text-gray-500") { plain "Ready to request" }
                span(class: "#{BADGE_XS} #{STATUS_SUCCESS}") { plain "Cleared funds" }
              end
              render_formatted_metric_value(format_money(@unsettled_amount, currency: @unsettled_currency))
              p(class: "#{TYPE_CAPTION} mt-2") do
                if @unsettled_amount.positive?
                  plain "Funds collected from settled transactions awaiting your next scheduled disbursement."
                else
                  plain "You currently have no unsettled funds available for early disbursement."
                end
              end
            end
          end

          # Amount section
          render UI::Drawer::Section.new(
            title:   "Payout amount",
            icon:    :credit_card,
            palette: "brand",
            hint:    "Leave blank to request your full unsettled balance, or specify a partial amount.",
            border:  true
          ) do
            div(class: "relative") do
              span(class: "absolute left-3.5 top-1/2 -translate-y-1/2 px-2 py-0.5 rounded " \
                          "bg-gray-100 #{TYPE_CAPTION} font-semibold pointer-events-none select-none") do
                plain @unsettled_currency
              end
              input(
                type:        "number",
                name:        "amount",
                min:         "1",
                max:         (@unsettled_amount > 0 ? (@unsettled_amount / 100.0).round(2) : nil),
                step:        "0.01",
                placeholder: @unsettled_amount > 0 ? sprintf("%.2f (Full balance)", @unsettled_amount / 100.0) : "0.00",
                class:       "#{INPUT_FIELD} !pl-16 font-mono text-[13.5px] tabular-nums"
              )
            end
            if @unsettled_amount.positive?
              p(class: "#{TYPE_CAPTION} mt-2") do
                plain "Maximum requestable: #{format_money(@unsettled_amount, currency: @unsettled_currency)}"
              end
            end
          end

          # Reason section
          render UI::Drawer::Section.new(
            title:   "Reason for early payout",
            icon:    :file,
            palette: "amber",
            hint:    "Minimum 10 characters. Be specific so our operations team can prioritise your request.",
            border:  false
          ) do
            textarea(
              name:        "reason",
              rows:        4,
              required:    true,
              minlength:   10,
              placeholder: "e.g. Urgent supplier payment due Friday — requesting early settlement of cleared MoMo collections.",
              class:       TEXTAREA_FIELD
            )
          end
        end

        # Pinned drawer footer
        div(class: "mt-auto flex-shrink-0 sticky bottom-0 z-10 border-t border-gray-100 bg-white px-6 py-4 flex items-center justify-between") do
          if standalone
            a(href: payouts_path,
              class: "text-[12.5px] text-gray-400 hover:text-gray-700 transition-colors no-underline") do
              plain "Cancel"
            end
          else
            button(type: "button",
                   data: { action: "click->drawer#close" },
                   class: "text-[12.5px] text-gray-400 hover:text-gray-700 transition-colors bg-transparent border-0 cursor-pointer p-0") do
              plain "Cancel"
            end
          end

          render UI::Button.new(variant: :primary, type: "submit", form: "payout-request-form") do
            render UI::Icon.new(:paper_plane, class: ICON_SM)
            plain "Submit request"
          end
        end
      end
    end
  end
end
