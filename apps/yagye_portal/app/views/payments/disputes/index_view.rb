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
      base = { tab: @tab, q: @query, reason: @reason,
               from: @date_from, to: @date_to }.reject { |_, v| v.blank? }
      render UI::ModeIndicator.new(
        active:   @mode_filter.presence || "live",
        href_for: ->(val) { disputes_path(base.merge(mode: val)) }
      )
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
        t.header    { toolbar_content }
        t.sub_header { active_filter_chips }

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
      return unless show_toolbar_controls?

      export_params = { tab: @tab, reason: @reason, from: @date_from,
                        to: @date_to, mode: @mode_filter }.reject { |_, v| v.blank? }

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
        a(href: new_disputes_export_path(export_params),
          class: "inline-flex items-center gap-[5px] px-3 h-8 border border-gray-200 rounded-[9px] " \
                 "text-[12.5px] font-medium text-gray-600 bg-white no-underline cursor-pointer " \
                 "transition-colors hover:border-gray-400 hover:text-gray-800",
          data: { turbo_frame: "modal-frame" }) do
          render UI::Icon.new(:download, class: "w-3 h-3")
          plain "Export"
        end
        render UI::FilterPopover.new(
          action:       disputes_path,
          from:         @date_from,
          to:           @date_to,
          query:        @query,
          reason:       @reason,
          mode:         @mode_filter,
          tab:          @tab,
          visible_keys: %w[reason date]
        )
      end
    end

    def active_filter_chips
      base = { tab: @tab, q: @query, mode: @mode_filter }.reject { |_, v| v.blank? }
      render UI::FilterActiveChips.new(
        from:    @date_from,
        to:      @date_to,
        reason:  @reason,
        remove_hrefs: {
          date:   disputes_path(base),
          reason: disputes_path(base.merge(from: @date_from, to: @date_to)),
          clear:  disputes_path(tab: @tab, q: @query, mode: @mode_filter)
        }
      )
    end

    def empty_message
      case @tab
      when "open" then "No open disputes at the moment."
      when "won"  then "No won disputes yet."
      when "lost" then "No lost disputes."
      else             "No disputes have been raised yet."
      end
    end

      def show_toolbar_controls?
        filters_active? || (@pagy && @pagy.count > 0)
      end

      def filters_active?
        [@query, @reason, @date_from, @date_to, @mode_filter,
         (@tab.present? && @tab != "all") ? @tab : nil].any?(&:present?)
      end
    end
  end
end
