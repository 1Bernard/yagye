# frozen_string_literal: true

module PricingPlans
  module DefaultRequests
    class ApproveModalView < ApplicationComponent
      include UI::Theme

      PROVIDER_LABEL = {
        "mtn_momo_gh"         => "MTN MoMo",
        "telecel_cash_gh"     => "Telecel Cash",
        "airteltigo_money_gh" => "AirtelTigo Money",
        "flutterwave"         => "Flutterwave",
        "paystack"            => "Paystack",
        "stripe"              => "Stripe"
      }.freeze

      def initialize(request:, plan:, affected_count: 0)
        @request        = request
        @plan           = plan
        @affected_count = affected_count.to_i
      end

      def view_template
        turbo_frame(id: "modal-frame") do
          div(class: MODAL_HEAD) do
            div do
              h2(class: TEXT_H2) { plain "Approve platform default change" }
              p(class: "#{TYPE_CAPTION} mt-0.5 text-gray-500") do
                plain "Review the rate and set an effective date before approving."
              end
            end
            button(type: "button", class: XBTN, data: { action: "click->modal#close" }) do
              render UI::Icon.new(:x, class: ICON_SM)
            end
          end

          form(action: approve_default_request_path(@request["id"]),
               method: "post",
               id:     "approve-form",
               data:   { turbo_frame: "_top" }) do
            input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)

            div(class: "#{MODAL_BODY} flex flex-col gap-4") do
              rate_preview_card
              affected_count_row
              effective_date_field
              irreversibility_note
            end

            div(class: MODAL_FOOT) do
              button(type: "button", class: BTN_SECONDARY,
                     data: { action: "click->modal#close" }) { plain "Cancel" }
              button(type: "submit", class: BTN_PRIMARY) { plain "Approve" }
            end
          end
        end
      end

      private

      def rate_preview_card
        cur   = @plan["currency"] || "GHS"
        mode  = @plan["fee_mode"] == "invoiced" ? "Invoiced monthly" : "Deducted from settlement"
        rules = (@plan["rules"] || []).reject { |r| r["specificity"].to_i < 0 }.first(5)

        div(class: "rounded-xl bg-gray-50 border border-gray-100 px-4 py-3") do
          div(class: "flex items-start justify-between mb-2") do
            div do
              p(class: "#{TYPE_BODY_MD} font-semibold text-gray-800") { plain @plan["name"] || @request["plan_name"] }
              p(class: TYPE_CAPTION) { plain "v#{@plan["version"]} · #{mode}" }
            end
            span(class: "#{BADGE} #{STATUS_INFO} shrink-0") { plain cur }
          end
          if rules.any?
            div(class: "mt-2 flex flex-col gap-0.5") do
              rules.each { |r| rule_summary_row(r, cur) }
            end
          end
        end
      end

      def rule_summary_row(rule, cur)
        method_label = rule["method"] ? rule["method"].tr("_", " ").split.map(&:capitalize).join(" ") : "All methods"
        prov_label   = rule["provider_code"]&.then { |c| PROVIDER_LABEL[c] || c } || "All providers"
        pct_bps      = rule["percentage_bps"].to_i
        pct_str      = pct_bps.positive? ? "#{"%.2f" % (pct_bps / 100.0)}%" : "—"
        min_str      = rule["minimum_fee"].to_i.positive? ? " · min #{format_money(rule["minimum_fee"].to_i, currency: cur)}" : ""

        p(class: "#{TYPE_MICRO} text-gray-600") do
          plain "#{method_label} (#{prov_label}): #{pct_str}#{min_str}"
        end
      end

      def affected_count_row
        return unless @affected_count > 0

        div(class: "flex items-start gap-2.5 rounded-xl bg-amber-50 border border-amber-200 px-4 py-3") do
          span(class: "text-amber-500 mt-0.5 shrink-0") { render UI::Icon.new(:users, class: "w-4 h-4") }
          p(class: TYPE_CAPTION) do
            strong(class: "font-semibold text-amber-800") { plain @affected_count.to_s }
            span(class: "text-amber-700") do
              plain " #{@affected_count == 1 ? "merchant" : "merchants"} currently on the platform default will move to this rate."
            end
          end
        end
      end

      def effective_date_field
        div do
          label(for: "scheduled_at_input",
                class: "block #{TYPE_MICRO} text-gray-500 font-medium mb-1.5") { plain "Effective date" }
          input(type:  "date",
                name:  "scheduled_at",
                id:    "scheduled_at_input",
                value: Date.today.to_s,
                min:   Date.today.to_s,
                class: "w-full border border-gray-200 rounded-xl px-3.5 py-2.5 #{TYPE_BODY_MD} " \
                       "text-gray-800 bg-white focus:outline-none focus:ring-2 " \
                       "focus:ring-indigo-500/20 focus:border-indigo-400")
          p(class: "#{TYPE_MICRO} text-gray-400 mt-1.5") do
            plain "Today = effective immediately. Set a future date to give merchants advance notice — "
            strong(class: "text-gray-500") { plain "30 days is industry standard." }
          end
        end
      end

      def irreversibility_note
        div(class: "flex items-start gap-2 rounded-xl bg-amber-50 border border-amber-200 px-4 py-3") do
          span(class: "text-amber-500 shrink-0 mt-0.5") { render UI::Icon.new(:alert_triangle, class: "w-4 h-4") }
          p(class: "#{TYPE_MICRO} text-amber-700") do
            plain "Once effective, this cannot be undone without submitting a new default request through peer approval."
          end
        end
      end
    end
  end
end
