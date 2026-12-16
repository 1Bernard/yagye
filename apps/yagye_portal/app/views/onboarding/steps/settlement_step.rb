# frozen_string_literal: true

module Onboarding
  module Steps
    class SettlementStep < ApplicationComponent
      include UI::Theme

      BRAND = UI::Theme::BRAND

      # Kept in sync with Settings::PayoutsPanel::GHANA_BANKS — same codes, same order.
      GHANA_BANKS = Settings::PayoutsPanel::GHANA_BANKS.freeze

      NETWORK_LABELS = Settings::PayoutsPanel::NETWORK_LABELS.freeze

      def initialize(progress:)
        @progress     = progress
        @destinations = progress.payout_destinations
      end

      def view_template
        div do
          step_header

          if @destinations.any?
            completed_state
          else
            entry_form
          end
        end
      end

      private

      def step_header
        div(class: "px-6 py-5 border-b border-gray-100") do
          div(class: "flex items-start justify-between gap-4 mb-3") do
            div(
              class: "w-9 h-9 rounded-xl flex items-center justify-center flex-shrink-0",
              style: "background: rgba(61,71,245,0.08); border: 1px solid rgba(61,71,245,0.16)"
            ) do
              span(class: "flex w-[15px] h-[15px]", style: "color: #{BRAND}") do
                render UI::Icon.new(:trending_up, class: "w-full h-full")
              end
            end
            span(
              class: "text-[11px] font-semibold px-[9px] py-[3px] rounded-full flex-shrink-0 mt-[5px]",
              style: "background: rgba(61,71,245,0.08); color: #{BRAND}"
            ) { plain "3 of 5" }
          end
          p(class: TYPE_TITLE) { plain "Payout Destination" }
          p(class: "#{TYPE_CAPTION} mt-[3px]") do
            plain "Add the account where your settled funds should be sent — mobile money or bank."
          end
        end
      end

      # ── Completed state ────────────────────────────────────────────────────────

      def completed_state
        dest = @destinations.first

        div(class: "px-6 py-5") do
          div(class: "flex items-center gap-3 p-4 rounded-xl border border-green-100 bg-green-50 mb-5") do
            span(class: "flex w-[16px] h-[16px] flex-shrink-0", style: "color: #{GREEN}") do
              render UI::Icon.new(:check_circle, class: "w-full h-full")
            end
            div(class: "flex-1 min-w-0") do
              p(class: "text-[13px] font-semibold text-green-800") { plain destination_label(dest) }
              p(class: "#{TYPE_CAPTION} text-green-700 font-mono mt-[1px]") { plain dest["masked_account"].to_s }
            end
            a(
              href:  settings_path(tab: "payouts"),
              class: "text-[12px] font-semibold shrink-0",
              style: "color: #{BRAND}"
            ) { plain "Manage →" }
          end

          div(class: "flex items-center justify-between pt-1") do
            a(href: verify_step_path("contact"), class: BTN_SECONDARY) do
              render UI::Icon.new(:arrow_left, class: ICON_SM)
              plain "Back"
            end
            a(href: verify_step_path("documents"), class: BTN_PRIMARY) do
              plain "Continue"
              render UI::Icon.new(:arrow_right, class: ICON_SM)
            end
          end
        end
      end

      # ── Entry form ─────────────────────────────────────────────────────────────

      def entry_form
        div(data: {
          controller:          "tabs",
          tabs_active_value:   "mobile_money",
          tabs_active_class:   "bg-white text-[#3D47F5] font-semibold shadow-sm",
          tabs_inactive_class: "text-gray-500 font-medium"
        }) do
          div(class: "px-6 pt-5") do
            div(class: "flex gap-1 p-1 rounded-xl bg-gray-100 mb-4") do
              [ [ "mobile_money", "Mobile Money" ], [ "bank", "Bank Account" ] ].each do |(key, label)|
                button(
                  type:  "button",
                  class: "flex-1 py-2 px-4 rounded-lg text-[13px] transition-all",
                  data: { action: "click->tabs#show", tabs_target: "tab", tabs_panel_param: key }
                ) { plain label }
              end
            end
          end

          momo_form
          bank_form
        end
      end

      def momo_form
        form(
          action: update_kyb_settlement_path,
          method: :post,
          data:   { tabs_target: "panel", tabs_id: "mobile_money" }
        ) do
          input(type: "hidden", name: "_method",            value: "patch")
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
          input(type: "hidden", name: "kind",               value: "mobile_money")

          div(class: "px-6 py-5 space-y-4") do
            div do
              label(class: "block #{TYPE_LABEL} mb-1.5") { plain "Network" }
              select(name: "network", class: SELECT_FIELD) do
                NETWORK_LABELS.each { |key, lbl| option(value: key) { plain lbl } }
              end
            end

            div do
              label(for: "settlement_msisdn", class: "block #{TYPE_LABEL} mb-1.5") do
                plain "Mobile Money Number"
              end
              input(
                type:        "tel",
                name:        "msisdn",
                id:          "settlement_msisdn",
                placeholder: "024 000 0000",
                class:       INPUT_FIELD
              )
              p(class: "#{TYPE_CAPTION} mt-1") { plain "Enter the number registered with your mobile money wallet." }
            end

            attestation_checkbox
            info_callout("Settlements are sent within 1–3 business days of the batch cutoff.")
          end

          step_footer(back_step: "contact")
        end
      end

      def bank_form
        form(
          action: update_kyb_settlement_path,
          method: :post,
          hidden: true,
          data:   { tabs_target: "panel", tabs_id: "bank" }
        ) do
          input(type: "hidden", name: "_method",            value: "patch")
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
          input(type: "hidden", name: "kind",               value: "bank")

          div(class: "px-6 py-5 space-y-4") do
            div do
              label(class: "block #{TYPE_LABEL} mb-1.5") { plain "Bank" }
              select(name: "bank_code", class: SELECT_FIELD) do
                GHANA_BANKS.each { |(lbl, val)| option(value: val) { plain lbl } }
              end
            end

            div do
              label(class: "block #{TYPE_LABEL} mb-1.5") { plain "Account Number" }
              input(type: "text", name: "account_number", placeholder: "1234567890",
                    class: INPUT_FIELD, autocomplete: "off")
            end

            div do
              label(class: "block #{TYPE_LABEL} mb-1.5") { plain "Confirm Account Number" }
              input(type: "text", name: "account_number_confirmation", placeholder: "1234567890",
                    class: INPUT_FIELD, autocomplete: "off")
            end

            div do
              label(class: "block #{TYPE_LABEL} mb-1.5") { plain "Account Name" }
              input(type: "text", name: "account_name",
                    placeholder: "Business name on account", class: INPUT_FIELD)
            end

            attestation_checkbox
            info_callout("Bank settlements may take 2–5 business days to process.")
          end

          step_footer(back_step: "contact")
        end
      end

      def attestation_checkbox
        div(class: "flex items-start gap-3 p-3 rounded-xl bg-gray-50 border border-gray-200") do
          input(type: "checkbox", name: "owner_attestation", value: "1", required: true,
                class: "mt-[2px] flex-shrink-0 accent-[#{BRAND}] cursor-pointer")
          p(class: "text-[12px] text-gray-600 leading-relaxed") do
            plain "I confirm that I am the sole owner of this account and that it is not " \
                  "owned or controlled by any third party. I authorise Yagye to disburse " \
                  "settlement funds to this account on my behalf."
          end
        end
      end

      def info_callout(text)
        div(
          class: "rounded-xl px-4 py-3 text-[13px]",
          style: "background: rgba(61,71,245,0.06); color: #{BRAND}"
        ) { plain text }
      end

      def step_footer(back_step: nil)
        div(class: "px-6 py-4 border-t border-gray-100 flex items-center justify-between") do
          if back_step
            a(href: verify_step_path(back_step), class: BTN_SECONDARY) do
              render UI::Icon.new(:arrow_left, class: ICON_SM)
              plain "Back"
            end
          else
            div
          end
          button(type: "submit", class: BTN_PRIMARY) do
            plain "Save & Continue"
            render UI::Icon.new(:arrow_right, class: ICON_SM)
          end
        end
      end

      def destination_label(dest)
        if dest["kind"] == "mobile_money"
          NETWORK_LABELS[dest["network"]] || dest["network"] || "Mobile Money"
        else
          dest["account_name"].presence || "Bank Account"
        end
      end
    end
  end
end
