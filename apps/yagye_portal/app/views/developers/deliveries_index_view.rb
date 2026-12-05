# frozen_string_literal: true

module Developers
  class DeliveriesIndexView < ApplicationComponent
    include UI::Theme

    PROVIDERS = %w[simulator mtn_momo_gh paystack flutterwave stripe].freeze
    STATES    = %w[pending processed failed].freeze

    def initialize(deliveries:, pagy:, state: nil, event_type: nil, from: nil, to: nil,
                   mode_filter: nil, active_tab: "outbound", events: [], has_more: false,
                   next_cursor: nil, provider_code: nil)
      @deliveries    = deliveries
      @pagy          = pagy
      @state         = state
      @event_type    = event_type
      @from          = from
      @to            = to
      @mode_filter   = mode_filter.presence || "live"
      @active_tab    = active_tab
      @events        = events
      @has_more      = has_more
      @next_cursor   = next_cursor
      @provider_code = provider_code
    end

    def view_template
      render Layout::Shell.new(
        active_nav:  :webhook_activity,
        title:       "Webhook Activity",
        breadcrumbs: [ { label: "Webhook Activity" } ]
      ) do
        render UI::PageHeader.new(
          title:    "Webhook Activity",
          subtitle: "Outbound delivery attempts and inbound PSP callbacks."
        ) do
          mode_segmented_control
        end

        tab_bar
        content_section
      end
    end

    private

    # ── Tabs (UI::Tabs, same pattern as Analytics) ───────────────────────────

    def tab_bar
      base = { mode: @mode_filter }

      render UI::Tabs.new do |t|
        t.tab "Outbound deliveries",
              href:   developers_deliveries_path(base.merge(tab: "outbound")),
              active: @active_tab == "outbound"
        t.tab "Inbound callbacks",
              href:   developers_deliveries_path(base.merge(tab: "inbound")),
              active: @active_tab == "inbound"
      end
    end

    # ── Mode control (always shown — applies to both tabs) ───────────────────

    def mode_segmented_control
      tab       = @active_tab
      state     = @state
      ev_type   = @event_type
      from      = @from
      to        = @to
      prov_code = @provider_code

      options = [
        [ "Live",       "live",       "#16a34a" ],
        [ "Simulation", "simulation", "#d97706" ],
        [ "All modes",  "all",        nil ]
      ]

      div(class: "inline-flex items-center bg-gray-100 p-[3px] rounded-[10px] gap-[2px]") do
        options.each do |(label, val, dot_color)|
          active = @mode_filter == val
          cls  = "inline-flex items-center gap-1.5 px-3 h-7 rounded-[8px] text-[12px] font-semibold no-underline transition-all "
          cls += active ? "bg-white text-gray-900 shadow-sm" : "text-gray-500 hover:text-gray-800"

          params = { tab: tab, mode: val,
                     state: state, event_type: ev_type,
                     from: from, to: to,
                     provider_code: prov_code }.reject { |_, v| v.blank? }

          a(href: developers_deliveries_path(params), class: cls) do
            span(style: "width:6px;height:6px;border-radius:50%;background:#{dot_color};flex-shrink:0") if dot_color
            plain label
          end
        end
      end
    end

    def outbound_toolbar
      filter_count = [ @state.presence, @event_type.presence,
                       (@from.presence || @to.presence) ].compact.count
      ev_type = @event_type
      mode    = @mode_filter

      div(class: "flex items-center gap-2") do
        form(action: developers_deliveries_path, method: "get",
             data: { controller: "filter-form", filter_form_target: "form" }) do
          input(type: "hidden", name: "tab",  value: "outbound")
          input(type: "hidden", name: "mode", value: mode)
          div(class: FILTER_SEARCH_WRAP) do
            span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
              render UI::Icon.new(:search, class: "w-full h-full")
            end
            input(type: "search", name: "event_type", value: ev_type,
                  placeholder: "Search by event type…",
                  class: FILTER_SEARCH_INPUT)
          end
        end

        a(href: filter_developers_deliveries_path(state: @state, event_type: @event_type,
                                                  from: @from, to: @to),
          class: "inline-flex items-center gap-[5px] px-3 h-8 border rounded-[9px] " \
                 "text-[12.5px] font-medium bg-white cursor-pointer transition-colors no-underline " \
                 "#{filter_count > 0 ? 'border-gray-400 text-gray-900' : 'border-gray-200 text-gray-600'} " \
                 "hover:border-gray-400",
          data: { turbo_frame: "drawer-frame" }) do
          render UI::Icon.new(:filter, class: "w-3 h-3")
          plain "Filters"
          if filter_count > 0
            span(class: "ml-[2px] inline-flex items-center justify-center w-4 h-4 rounded-full " \
                        "text-white text-[9px] font-bold leading-none",
                 style: "background:#{BRAND}") { plain filter_count.to_s }
          end
        end
      end
    end

    def inbound_toolbar
      provider_code = @provider_code
      event_type    = @event_type
      state         = @state
      mode          = @mode_filter

      form(action: developers_deliveries_path, method: "get",
           class: "flex flex-wrap items-center gap-2",
           data: { controller: "filter-form", filter_form_target: "form" }) do
        input(type: "hidden", name: "tab",  value: "inbound")
        input(type: "hidden", name: "mode", value: mode)

        select(name: "provider_code", class: SELECT_CLASS, style: "min-width:160px") do
          option(value: "", selected: provider_code.blank?) { plain "All providers" }
          PROVIDERS.each do |p|
            option(value: p, selected: provider_code == p) do
              plain p.gsub("_", " ").split.map(&:capitalize).join(" ")
            end
          end
        end

        div(class: FILTER_SEARCH_WRAP) do
          span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
            render UI::Icon.new(:search, class: "w-full h-full")
          end
          input(type: "search", name: "event_type", value: event_type,
                placeholder: "Event type…",
                class: FILTER_SEARCH_INPUT, style: "min-width:180px")
        end

        select(name: "state", class: SELECT_CLASS, style: "min-width:120px") do
          option(value: "", selected: state.blank?) { plain "All states" }
          STATES.each do |s|
            option(value: s, selected: state == s) { plain s.capitalize }
          end
        end

        button(type: "submit",
               class: "px-3 h-8 rounded-[9px] border border-gray-200 bg-white " \
                      "text-[12.5px] font-medium text-gray-700 hover:border-gray-400 transition-colors") do
          plain "Filter"
        end

        if provider_code.present? || event_type.present? || state.present?
          a(href: developers_deliveries_path(tab: "inbound", mode: mode),
            class: "px-3 h-8 rounded-[9px] border border-red-200 bg-red-50 " \
                   "text-[12.5px] font-medium text-red-600 hover:border-red-400 transition-colors no-underline flex items-center") do
            plain "Clear"
          end
        end
      end
    end

    # ── Content (datatable, no header block) ─────────────────────────────────

    def content_section
      if @active_tab == "inbound"
        inbound_table
        inbound_load_more if @has_more
      else
        outbound_table
      end
    end

    def outbound_table
      render UI::Datatable.new(
        records:       @deliveries,
        pagy:          @pagy,
        empty_message: "No webhook delivery attempts in the last 30 days."
      ) do |t|
        t.header { outbound_toolbar }

        t.column("Merchant") do |d|
          code  = d.merchant_code.to_s
          name  = d.portal_merchant&.trading_name.presence ||
                  d.portal_merchant&.legal_name.presence ||
                  PortalMerchant.display_name_for(code)
          short = PortalMerchant.short_code(code)
          if name.present? && name != code
            div do
              span(class: "text-[13px] font-medium text-gray-800") { plain name }
              span(class: "block text-[11px] text-gray-400 font-mono mt-px", title: code) { plain short }
            end
          else
            span(class: TYPE_MONO, title: code) { plain short.presence || "—" }
          end
        end

        t.column("Event") do |d|
          div do
            p(class: TYPE_BODY_MD) { plain d.event_type }
            p(class: TYPE_CAPTION) { plain d.short_event_id }
          end
        end

        t.column("Endpoint") do |d|
          code(class: "#{TYPE_MONO} text-[11px] truncate max-w-[200px] block") do
            plain(d.portal_webhook_endpoint&.url || "—")
          end
        end

        t.column("Status") { |d| render UI::StatusBadge.new(status: d.state) }

        t.column("HTTP") do |d|
          if d.response_status
            color = d.response_status.between?(200, 299) ? "#16a34a" : "#dc2626"
            bg    = d.response_status.between?(200, 299) ? "#f0fdf4" : "#fef2f2"
            span(class: "text-[11.5px] font-semibold px-2 py-[2px] rounded-full font-mono",
                 style: "color:#{color};background:#{bg}") { plain d.response_status.to_s }
          elsif (err_label = d.transport_error_summary)
            span(class: "text-[11px] font-medium px-2 py-[2px] rounded-full text-red-600 bg-red-50") { plain err_label }
          else
            span(class: TYPE_CAPTION) { plain "—" }
          end
        end

        t.column("Duration") { |d| span(class: TYPE_CAPTION) { plain d.formatted_duration } }
        t.column("Attempt")  { |d| span(class: TYPE_CAPTION) { plain d.attempt.to_s } }
        t.column("Sent")     { |d| span(class: TYPE_CAPTION) { plain fmt_datetime(d.last_applied_at) } }

        t.actions do |d|
          a(href: developers_delivery_path(d),
            class: DROPDOWN_ITEM,
            data:  { turbo_frame: "drawer-frame" }) do
            render UI::Icon.new(:eye, class: ICON_SM)
            plain "Inspect"
          end
        end
      end
    end

    def inbound_table
      render UI::Datatable.new(
        records:       @events,
        empty_message: "No inbound callbacks match the current filters."
      ) do |t|
        t.header { inbound_toolbar }

        t.column("Provider") do |e|
          code  = e["provider_code"].to_s
          color = case code
                  when "simulator"   then "#6366f1"
                  when "mtn_momo_gh" then "#f59e0b"
                  when "paystack"    then "#059669"
                  when "flutterwave" then "#f97316"
                  when "stripe"      then "#7c3aed"
                  else "#6b7280"
                  end
          label = code.gsub("_", " ").split.map(&:capitalize).join(" ")
          span(class: "inline-flex items-center gap-1.5 px-2 py-[2px] rounded-full text-[11px] font-semibold",
               style: "background:#{color}18;color:#{color};border:1px solid #{color}33") { plain label }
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
          event_id = e["id"]
          a(href: ops_incoming_webhook_path(event_id),
            class: DROPDOWN_ITEM,
            data:  { turbo_frame: "drawer-frame" }) do
            render UI::Icon.new(:eye, class: ICON_SM)
            plain "Inspect"
          end
        end
      end
    end

    def inbound_load_more
      div(class: "flex justify-end mt-4") do
        a(href: developers_deliveries_path(
            tab:           "inbound",
            mode:          @mode_filter,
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

    SELECT_CLASS = "h-8 px-2 rounded-[9px] border border-gray-200 bg-white " \
                   "text-[12.5px] text-gray-700 hover:border-gray-400 transition-colors".freeze
  end
end
