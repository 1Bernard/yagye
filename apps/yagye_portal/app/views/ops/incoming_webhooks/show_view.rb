# frozen_string_literal: true

module Ops
  module IncomingWebhooks
    # Rendered inside the shared drawer-frame turbo frame.
    class ShowView < ApplicationComponent
      include UI::Theme

      def initialize(event:)
        @event = event
      end

      def view_template
        turbo_frame_tag "drawer-frame", class: "flex flex-col min-h-full w-full" do
          drawer_header
          drawer_body
        end
      end

      private

      def drawer_header
        div(class: "#{DRAWER_HEAD} flex-shrink-0") do
          div(class: "flex items-center gap-3 min-w-0") do
            div(class: "w-8 h-8 rounded-lg flex items-center justify-center flex-shrink-0",
                style: "background:#{provider_color}18") do
              span(class: "flex w-[14px] h-[14px]", style: "color:#{provider_color}") do
                render UI::Icon.new(:download, class: "w-full h-full")
              end
            end
            div(class: "min-w-0") do
              p(class: TYPE_MICRO) { plain @event["provider_code"] }
              p(class: "text-[14px] font-semibold truncate", style: "color:var(--ink)") do
                plain @event["event_type"]
              end
            end
          end
          button(type: "button", class: XBTN,
                 data: { action: "click->drawer#close" },
                 aria: { label: "Close drawer" }) do
            render UI::Icon.new(:x, class: ICON_SM)
          end
        end
      end

      def drawer_body
        div(class: "p-6 pb-20 flex flex-col gap-5") do
          summary_card
          error_card if @event["error"].present?
          raw_body_card
        end
      end

      def summary_card
        div(class: "bg-gray-50 border border-gray-100 rounded-2xl px-5 py-[18px]") do
          div(class: "flex items-center gap-[10px] mb-3") do
            render UI::StatusBadge.new(status: @event["state"])
            sig_badge
          end

          detail_row("Provider",    @event["provider_code"])
          detail_row("Event type",  @event["event_type"])
          detail_row("Event ID",    @event["event_id"], mono: true)
          detail_row("Attempts",    @event["attempt_count"].to_s)
          detail_row("Received",    fmt_time(@event["inserted_at"]))
          detail_row("Processed",   fmt_time(@event["processed_at"]))
        end
      end

      def error_card
        div(class: "bg-red-50 border border-red-100 rounded-2xl px-5 py-4") do
          p(class: "text-[11px] font-semibold uppercase tracking-wider text-red-500 mb-2") do
            plain "Processing error"
          end
          pre(class: "text-[11.5px] font-mono text-red-700 whitespace-pre-wrap break-all m-0") do
            plain @event["error"]
          end
        end
      end

      def raw_body_card
        pretty = pretty_json(@event["raw_body"])

        div(class: "rounded-2xl overflow-hidden border border-gray-100") do
          div(class: "px-[18px] py-[12px] bg-[#161b22] border-b border-[#30363d]") do
            p(class: "text-[10.5px] font-semibold tracking-wider uppercase text-[#8b949e]") do
              plain "Raw body"
            end
          end
          div(class: "bg-[#0d1117]") do
            div(class: "flex items-center justify-between px-[18px] py-[10px] border-b border-[#30363d]") do
              span(class: "text-[10px] font-mono font-semibold tracking-wider uppercase text-[#8b949e]") do
                plain "JSON"
              end
              button(type: "button",
                     class: "flex items-center gap-[4px] text-[10.5px] text-[#8b949e] hover:text-[#c9d1d9] transition-colors cursor-pointer bg-transparent border-0",
                     data: { controller: "clipboard", clipboard_text_value: pretty, action: "click->clipboard#copy" }) do
                render UI::Icon.new(:copy, class: "w-[10px] h-[10px]")
                span(data: { clipboard_target: "label" }) { plain "Copy" }
              end
            end
            div(class: "px-[18px] py-[14px] overflow-x-auto max-h-[480px] overflow-y-auto") do
              pre(class: "text-[11.5px] leading-[1.7] font-mono m-0 whitespace-pre text-[#c9d1d9]",
                  data: { controller: "json-highlight" }) do
                plain pretty
              end
            end
          end
        end
      end

      def sig_badge
        if @event["signature_valid"]
          span(class: "ml-auto text-[11px] font-semibold text-green-600") { plain "✓ Signature valid" }
        else
          span(class: "ml-auto text-[11px] font-semibold text-red-500") { plain "✗ Signature invalid" }
        end
      end

      def detail_row(label, value = nil, mono: false)
        div(class: "flex items-center justify-between py-1.5 border-b border-gray-100 last:border-0") do
          span(class: TYPE_CAPTION) { plain label }
          if block_given?
            yield
          else
            span(class: (mono ? TYPE_MONO : TYPE_BODY_MD)) { plain value.to_s.presence || "—" }
          end
        end
      end

      def fmt_time(iso)
        return "—" if iso.blank?
        Time.parse(iso).strftime("%d %b %Y, %H:%M:%S UTC")
      rescue ArgumentError
        "—"
      end

      def pretty_json(raw)
        parsed = JSON.parse(raw.to_s)
        JSON.pretty_generate(parsed)
      rescue JSON::ParserError
        raw.to_s
      end

      def provider_color
        case @event["provider_code"]
        when "simulator"    then "#6366f1"
        when "mtn_momo_gh"  then "#f59e0b"
        when "paystack"     then "#059669"
        when "flutterwave"  then "#f97316"
        when "stripe"       then "#7c3aed"
        else "#6b7280"
        end
      end
    end
  end
end
