# frozen_string_literal: true

module Ops
  module IncomingWebhooks
    class IndexView < ApplicationComponent
      include UI::Theme

      PROVIDERS = %w[simulator mtn_momo_gh paystack flutterwave stripe].freeze
      STATES    = %w[pending processed failed].freeze

      def initialize(events:, has_more:, next_cursor:, provider_code:, event_type:, state:)
        @events        = events
        @has_more      = has_more
        @next_cursor   = next_cursor
        @provider_code = provider_code
        @event_type    = event_type
        @state         = state
      end

      def view_template
        render Layout::Shell.new(
          active_nav:  :incoming_webhooks,
          title:       "Incoming Webhooks",
          breadcrumbs: [ { label: "Incoming Webhooks" } ]
        ) do
          render UI::PageHeader.new(
            title:    "Incoming webhooks",
            subtitle: "Raw inbound callbacks from external PSPs and the simulator. Each row is one webhook_events record."
          )

          stat_band
          toolbar
          events_table
          pagination_footer if @has_more
        end
      end

      private

      def stat_band
        total      = @events.size
        processed  = @events.count { |e| e["state"] == "processed" }
        failed     = @events.count { |e| e["state"] == "failed" }

        render UI::Grid.new(columns: 3) do
          stat_cell("Loaded",    total.to_s,     sub: "Events in this page")
          stat_cell("Processed", processed.to_s, sub: "Successfully handled")
          stat_cell("Failed",    failed.to_s,    sub: "Errored or unknown event")
        end
      end

      def toolbar
        form(action: ops_incoming_webhooks_path, method: "get",
             class: "flex flex-wrap items-center gap-2 mb-4") do
          provider_select
          event_type_input
          state_select
          button(type: "submit",
                 class: "px-3 h-8 rounded-[9px] border border-gray-200 bg-white " \
                        "text-[12.5px] font-medium text-gray-700 hover:border-gray-400 transition-colors") do
            plain "Filter"
          end
          if any_filter?
            a(href: ops_incoming_webhooks_path,
              class: "px-3 h-8 rounded-[9px] border border-red-200 bg-red-50 " \
                     "text-[12.5px] font-medium text-red-600 hover:border-red-400 transition-colors no-underline flex items-center") do
              plain "Clear"
            end
          end
        end
      end

      def provider_select
        select(name: "provider_code", class: SELECT_CLASS, style: "min-width:160px") do
          option(value: "", selected: @provider_code.blank?) { plain "All providers" }
          PROVIDERS.each do |p|
            option(value: p, selected: @provider_code == p) { plain p }
          end
        end
      end

      def event_type_input
        input(type: "search", name: "event_type", value: @event_type,
              placeholder: "Event type…",
              class: FILTER_SEARCH_INPUT, style: "min-width:180px")
      end

      def state_select
        select(name: "state", class: SELECT_CLASS, style: "min-width:120px") do
          option(value: "", selected: @state.blank?) { plain "All states" }
          STATES.each do |s|
            option(value: s, selected: @state == s) { plain s.capitalize }
          end
        end
      end

      def events_table
        render UI::Datatable.new(records: @events,
                                 empty_message: "No webhook events match the current filters.") do |t|
          t.column("Provider") do |e|
            provider_badge(e["provider_code"])
          end

          t.column("Event type") do |e|
            div do
              p(class: "text-[13px] font-medium") { plain e["event_type"] }
              p(class: TYPE_MONO + " text-[10px] text-gray-400 mt-px truncate max-w-[200px]") { plain e["event_id"] }
            end
          end

          t.column("Status") { |e| render UI::StatusBadge.new(status: e["state"]) }

          t.column("Sig") do |e|
            if e["signature_valid"]
              span(class: "text-green-600 text-[11px] font-semibold") { plain "✓ Valid" }
            else
              span(class: "text-red-500 text-[11px] font-semibold") { plain "✗ Invalid" }
            end
          end

          t.column("Attempts", class: "text-right tabular-nums") do |e|
            span(class: TYPE_CAPTION) { plain e["attempt_count"].to_s }
          end

          t.column("Received") do |e|
            span(class: TYPE_CAPTION) do
              plain e["inserted_at"] ? fmt_datetime(Time.parse(e["inserted_at"])) : "—"
            end
          end

          t.actions do |e|
            a(href: ops_incoming_webhook_path(e["id"]),
              class: DROPDOWN_ITEM,
              data:  { turbo_frame: "drawer-frame" }) do
              render UI::Icon.new(:eye, class: ICON_SM)
              plain "Inspect"
            end
          end
        end
      end

      def pagination_footer
        div(class: "flex justify-end mt-4") do
          a(href: ops_incoming_webhooks_path(
              provider_code: @provider_code,
              event_type:    @event_type,
              state:         @state,
              after:         @next_cursor
            ),
            class: "px-4 h-8 rounded-[9px] border border-gray-200 bg-white " \
                   "text-[12.5px] font-medium text-gray-700 hover:border-gray-400 transition-colors no-underline flex items-center") do
            plain "Load more"
          end
        end
      end

      def provider_badge(code)
        color = case code
                when "simulator"    then "#6366f1"
                when "mtn_momo_gh"  then "#f59e0b"
                when "paystack"     then "#059669"
                when "flutterwave"  then "#f97316"
                when "stripe"       then "#7c3aed"
                else "#6b7280"
                end
        label = code.to_s.gsub("_", " ").split.map(&:capitalize).join(" ")
        span(class: "inline-flex items-center gap-1.5 px-2 py-[2px] rounded-full text-[11px] font-semibold",
             style: "background:#{color}18;color:#{color};border:1px solid #{color}33") do
          plain label
        end
      end

      def any_filter?
        @provider_code.present? || @event_type.present? || @state.present?
      end

      SELECT_CLASS = "h-8 px-2 rounded-[9px] border border-gray-200 bg-white " \
                     "text-[12.5px] text-gray-700 hover:border-gray-400 transition-colors".freeze
    end
  end
end
