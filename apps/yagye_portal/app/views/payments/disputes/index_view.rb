# frozen_string_literal: true

module Payments
  module Disputes
  class IndexView < ApplicationComponent
    include UI::Theme

    TABS = [
      { key: "all",  label: "All"  },
      { key: "open", label: "Open" },
      { key: "won",  label: "Won"  },
      { key: "lost", label: "Lost" }
    ].freeze

    def initialize(tab: "all", disputes: [], pagy: nil, query: nil, reason: nil,
                   date_from: nil, date_to: nil, mode_filter: nil, show_mode_switcher: false, stats: {})
      @tab                = tab
      @disputes           = disputes
      @pagy               = pagy
      @query              = query
      @reason             = reason
      @date_from          = date_from
      @date_to            = date_to
      @mode_filter        = mode_filter
      @show_mode_switcher = show_mode_switcher
      @stats              = stats
    end

    def view_template
      render Layout::Shell.new(
        active_nav: :disputes,
        title:      "Disputes",
        breadcrumbs: [ { label: "Disputes" } ]
      ) do
        render UI::PageHeader.new(
          title:    "Disputes",
          subtitle: "Chargebacks and disputes raised against your transactions."
        ) do
          mode_segmented_control if @show_mode_switcher
        end
        stat_band
        tab_bar
        disputes_table
      end
    end

    private

    def stat_band
      render UI::Grid.new(columns: 4) do
        stat_cell("Open Disputes", @stats[:open].to_s,         sub: "Awaiting merchant response")
        stat_cell("Won",           @stats[:won].to_s,          sub: "Resolved in your favour")
        stat_cell("Lost",          @stats[:lost].to_s,         sub: "Deducted from settlement")
        stat_cell("SLA Breached",  @stats[:sla_breached].to_s, sub: @stats[:sla_breached].to_i.zero? ? "All within SLA deadline" : "Past network response window")
      end
    end

    def mode_segmented_control
      active_mode = @mode_filter.presence || "live"
      base = { tab: @tab, q: @query, reason: @reason,
               from: @date_from, to: @date_to }.reject { |_, v| v.blank? }
      options = [
        [ "Live",       "live",       "#16a34a" ],
        [ "Simulation", "simulation", "#d97706" ],
        [ "All modes",  "all",        nil ]
      ]

      div(class: "inline-flex items-center bg-gray-100 p-[3px] rounded-[10px] gap-[2px]") do
        options.each do |(label, val, dot_color)|
          active = active_mode == val
          cls = "inline-flex items-center gap-1.5 px-3 h-7 rounded-[8px] text-[12px] font-semibold no-underline transition-all "
          cls += active ? "bg-white text-gray-900 shadow-sm" : "text-gray-500 hover:text-gray-800"
          a(href: disputes_path(base.merge(mode: val)), class: cls) do
            if dot_color
              span(style: "width:6px;height:6px;border-radius:50%;background:#{dot_color};flex-shrink:0")
            end
            plain label
          end
        end
      end
    end

    def tab_bar
      base = { q: @query, reason: @reason, from: @date_from, to: @date_to,
               mode: @mode_filter }.reject { |_, v| v.blank? }
      render UI::Tabs.new do |t|
        TABS.each do |tab|
          t.tab tab[:label],
                href:   disputes_path(base.merge(tab: tab[:key])),
                active: @tab == tab[:key]
        end
      end
    end

    def disputes_table
      offset = @pagy ? @pagy.offset : 0

      render UI::Datatable.new(records: @disputes, pagy: @pagy,
                               empty_message: empty_message) do |t|
        t.header { toolbar_content }

        t.column("#", class: "text-gray-400 tabular-nums text-right w-8") do |_, i|
          plain((offset + i + 1).to_s)
        end
        t.column("Amount")    { |d| plain d.formatted_amount }
        t.column("Reason")    { |d| plain d.reason.humanize }
        t.column("Reference", class: "font-mono text-[11.5px]") { |d| plain d.reference }
        t.column("Payment",   class: "font-mono text-[11.5px]") { |d| plain d.payment_reference }
        t.column("Status")    { |d| render UI::StatusBadge.new(status: d.status) }
        t.column("SLA") do |d|
          if d.network_deadline.present? && d.open?
            deadline = (Date.parse(d.network_deadline) rescue nil)
            if deadline
              days = (deadline - Date.current).to_i
              if days < 0
                cls, label = STATUS_FAILED, "Overdue"
              else
                date_str  = deadline.strftime("%-d %b")
                countdown = days == 0 ? "today" : days == 1 ? "tomorrow" : "#{days}d left"
                label     = "#{date_str} · #{countdown}"
                cls       = days <= 2 ? STATUS_FAILED : days <= 6 ? STATUS_WARNING : STATUS_SUCCESS
              end
              span(class: "#{cls} #{BADGE} whitespace-nowrap") { plain label }
            else
              span(class: "text-[11px] text-gray-400") { plain "—" }
            end
          else
            span(class: "text-[11px] text-gray-400") { plain "—" }
          end
        end
        t.column("Opened") { |d| plain fmt_date(d.created_at) }

        t.actions do |d|
          a(href: dispute_path(d), class: DROPDOWN_ITEM) do
            render UI::Icon.new(:eye, class: ICON_SM)
            plain "Review"
          end
        end
      end
    end

    # ── Toolbar ───────────────────────────────────────────────────────────────

    def toolbar_content
      filter_count = [ @reason.present?, @date_from.present?, @date_to.present? ].count(true)

      form(action: disputes_path, method: "get",
           data: { controller: "filter-form", filter_form_target: "form" }) do
        input(type: "hidden", name: "tab",  value: @tab)
        input(type: "hidden", name: "mode", value: @mode_filter) if @mode_filter.present?
        div(class: FILTER_SEARCH_WRAP) do
          span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
            render UI::Icon.new(:search, class: "w-full h-full")
          end
          input(type: "search", name: "q", value: @query,
                placeholder: "Search reference or payment ID…",
                class: FILTER_SEARCH_INPUT)
        end
      end

      div(class: "flex items-center gap-2") do
        export_dropdown
        filter_btn(filter_count)
      end
    end

    def export_dropdown
      base = { tab: @tab, q: @query, reason: @reason,
               from: @date_from, to: @date_to }.reject { |_, v| v.blank? }

      div(class: "relative", data: { controller: "dropdown" }) do
        button(type: "button",
               class: "inline-flex items-center gap-[5px] px-3 h-8 border border-gray-200 rounded-[9px] " \
                      "text-[12.5px] font-medium text-gray-600 bg-white cursor-pointer transition-colors " \
                      "hover:border-gray-400 hover:text-gray-800",
               data: { action: "click->dropdown#toggle" }) do
          render UI::Icon.new(:download, class: "w-3 h-3")
          plain "Export"
          render UI::Icon.new(:chev, class: "w-3 h-3 ml-px text-gray-400")
        end
        div(class: "#{DROPDOWN_MENU} top-full mt-1 right-0 min-w-[170px]",
            data: { dropdown_target: "menu" }) do
          p(class: DROPDOWN_TITLE) { plain "Export as" }
          a(href: disputes_path(base.merge(format: :csv)),  class: DROPDOWN_ITEM) do
            render UI::Icon.new(:file, class: ICON_SM)
            plain "CSV"
          end
          a(href: disputes_path(base.merge(format: :xlsx)), class: DROPDOWN_ITEM) do
            render UI::Icon.new(:file, class: ICON_SM)
            plain "Excel (.xlsx)"
          end
          a(href: disputes_path(base.merge(format: :pdf)),  class: DROPDOWN_ITEM) do
            render UI::Icon.new(:file, class: ICON_SM)
            plain "PDF"
          end
        end
      end
    end

    def filter_btn(filter_count)
      a(href: filter_disputes_path(tab: @tab, q: @query, reason: @reason,
                                   from: @date_from, to: @date_to),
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
               style: "background:#{BRAND}") do
            plain filter_count.to_s
          end
        end
      end
    end

    def empty_message
      case @tab
      when "open" then "No open disputes at the moment."
      when "won"  then "No won disputes yet."
      when "lost" then "No lost disputes."
      else             "No disputes have been raised yet."
      end
    end
  end
  end
end
