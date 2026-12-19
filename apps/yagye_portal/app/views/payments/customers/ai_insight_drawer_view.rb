# frozen_string_literal: true

module Payments
  module Customers
    class AiInsightDrawerView < ApplicationComponent
      include UI::Theme

      def initialize(customer:, insight:)
        @customer = customer || {}
        @insight  = insight
      end

      def view_template
        turbo_frame_tag "drawer-frame" do
          div(class: DRAWER_HEAD) do
            div do
              p(class: TYPE_TITLE) { plain "Customer Intelligence" }
              p(class: "#{TYPE_CAPTION} mt-[3px]") do
                name = @customer["name"]&.presence || @customer["id"]
                plain name
              end
            end
            button(type: "button", class: XBTN,
                   data: { action: "click->drawer#close" }) { plain "✕" }
          end

          div(class: "flex-1 overflow-y-auto") do
            if @insight
              narrative_section
              actions_section if @insight.suggested_actions.any?
              signals_section
              footer_note
            else
              generating_section
            end
          end
        end
      end

      private

      def narrative_section
        div(class: "px-5 py-5 border-b border-gray-100") do
          div(class: "rounded-xl p-4",
              style: "background:#{TINT_BRAND};border:1px solid rgba(61,71,245,0.12)") do
            p(class: "text-[13px] font-medium leading-relaxed whitespace-pre-line",
              style: "color:#{BRAND_DARK}") do
              plain @insight.content
            end
          end
        end
      end

      def actions_section
        div(class: "px-5 py-5 border-b border-gray-100") do
          p(class: TYPE_MICRO) { plain "Suggested actions" }
          div(class: "mt-3 flex flex-col gap-2.5") do
            @insight.suggested_actions.each do |action|
              div(class: "rounded-xl px-4 py-3 border border-gray-100 bg-gray-50") do
                p(class: "text-[12.5px] font-semibold text-gray-900 mb-[2px]") { plain action["action"] }
                p(class: "text-[12px] text-gray-500 leading-relaxed")           { plain action["description"] }
              end
            end
          end
        end
      end

      def signals_section
        b = @customer["behaviour"]
        return unless b&.any?

        div(class: "px-5 py-5 border-b border-gray-100") do
          p(class: TYPE_MICRO) { plain "Behavioural signals" }
          div(class: "mt-3 flex flex-col gap-2") do
            if b["churn_risk"].present?
              signal_label_row("Churn risk") { churn_badge(b["churn_risk"]) }
            end
            if b["clv_trend"].present?
              signal_label_row("Volume trend") { trend_badge(b["clv_trend"]) }
            end
            signal_label_row("Lapsed") { lapsed_badge(b["is_lapsed"]) }
            if b["payment_count_30d"]
              signal_label_row("Payments (30d)") { plain b["payment_count_30d"].to_s }
            end
            if b["preferred_method"].present?
              signal_label_row("Preferred") { plain b["preferred_method"].humanize }
            end
          end
        end
      end

      def signal_label_row(label, &block)
        div(class: "flex items-center justify-between py-[5px]") do
          p(class: "text-[12.5px] text-gray-500") { plain label }
          div(&block)
        end
      end

      CHURN_BADGE_CFG = {
        "low"    => { label: "Low",    css: "bg-green-50 text-green-700" },
        "medium" => { label: "Medium", css: "bg-amber-50 text-amber-700" },
        "high"   => { label: "High",   css: "bg-red-50 text-red-700" }
      }.freeze

      TREND_BADGE_CFG = {
        "growing"  => { label: "Growing",  css: "bg-green-50 text-green-700" },
        "stable"   => { label: "Stable",   css: STATUS_NEUTRAL },
        "declining"=> { label: "Declining",css: "bg-amber-50 text-amber-700" },
        "new"      => { label: "New",      css: STATUS_NEUTRAL }
      }.freeze

      def churn_badge(risk)
        cfg = CHURN_BADGE_CFG[risk]
        if cfg
          span(class: "#{BADGE} #{cfg[:css]}") { plain cfg[:label] }
        else
          plain risk.humanize
        end
      end

      def trend_badge(trend)
        cfg = TREND_BADGE_CFG[trend]
        if cfg
          span(class: "#{BADGE} #{cfg[:css]}") { plain cfg[:label] }
        else
          plain trend.humanize
        end
      end

      def lapsed_badge(lapsed)
        if lapsed
          span(class: "#{BADGE} #{STATUS_WARNING}") { plain "Yes" }
        else
          p(class: "text-[12.5px] text-gray-700") { plain "No" }
        end
      end

      def generating_section
        div(class: "px-5 py-10 flex flex-col items-center text-center gap-3") do
          div(class: "w-10 h-10 rounded-full flex items-center justify-center",
              style: "background:#{TINT_BRAND}") do
            span(class: "text-lg", style: "color:#{BRAND_DARK}") { plain "✦" }
          end
          p(class: "text-[13px] font-semibold text-gray-800") { plain "Generating insights…" }
          p(class: "#{TYPE_CAPTION} max-w-[220px]") do
            plain "This takes a moment. Check back shortly."
          end
        end
      end

      def footer_note
        return unless @insight&.generated_at

        div(class: "px-5 pb-5 pt-2") do
          p(class: TYPE_MICRO) do
            plain "Generated #{time_ago_in_words(@insight.generated_at)} ago · AI-generated, not financial advice"
          end
        end
      end
    end
  end
end
