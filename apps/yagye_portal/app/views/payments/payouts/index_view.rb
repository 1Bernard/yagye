# frozen_string_literal: true

module Payments
  module Payouts
    class IndexView < ApplicationComponent
      include UI::Theme

      TABS = [
        { key: "",                  label: "All"             },
        { key: "settled",           label: "Queued"          },
        { key: "awaiting_approval", label: "Pending dispatch" },
        { key: "dispatched",        label: "Sent"            },
        { key: "reconciled",        label: "Confirmed"       },
        { key: "dispatch_rejected", label: "Failed"          }
      ].freeze

      def initialize(payouts:, pagy:, state_filter: nil, query: nil, from: nil, to: nil,
                     view: "list", stats: {}, pending_requests_count: 0)
        @payouts      = payouts
        @pagy         = pagy
        @state_filter = state_filter
        @query        = query
        @from         = from
        @to           = to
        @view                   = view
        @stats                  = stats
        @pending_requests_count = pending_requests_count
      end

      def view_template
        render Layout::Shell.new(
          active_nav:  :payouts,
          title:       "Payouts",
          breadcrumbs: [ { label: "Payouts" } ]
        ) do
          render UI::PageHeader.new(
            title:    "Payouts",
            subtitle: "Scheduled and completed disbursements to your bank account."
          ) do
            if Current.mode == "live" && policy(PortalPayoutRequest).create?
              render UI::Button.new(variant: :primary, href: new_payout_request_path,
                                   data: { turbo_frame: "drawer-frame" }) do
                render UI::Icon.new(:plus, class: ICON_SM)
                plain "Request payout"
              end
            end
          end

          stat_band
          pending_requests_banner
          tab_bar
          @view == "grid" ? payouts_grid_section : payouts_list_section
        end
      end

      private

      def stat_band
        cur             = @stats[:currency] || "GHS"
        paid_mtd        = @stats[:paid_mtd].to_i
        unsettled       = @stats[:unsettled].to_i
        next_value_date = @stats[:next_value_date]
        failed_30d      = @stats[:failed_30d].to_i

        paid_label      = format_money(paid_mtd, currency: cur)
        unsettled_label = unsettled.positive? ? format_money(unsettled, currency: cur) : "—"
        next_label      = next_value_date ? fmt_date(next_value_date) : "—"

        render UI::Grid.new(columns: 4) do
          stat_cell("Total paid (MTD)", paid_label,      sub: "Disbursed this month")
          stat_cell("Unsettled",        unsettled_label, sub: unsettled.positive? ? "Awaiting next batch" : "No unsettled balance")
          stat_cell("Next settlement",  next_label,      sub: next_value_date ? "Scheduled value date" : "None scheduled")
          stat_cell("Failed (30d)",     failed_30d.to_s, sub: failed_30d.zero? ? "All disbursements succeeded" : "Failed in last 30 days")
        end
      end

      def pending_requests_banner
        count = @pending_requests_count
        return if count.zero?

        label = current_user.internal_staff? \
          ? "#{count} early payout request#{"s" if count != 1} awaiting review" \
          : "Your payout request is under review"

        div(class: "mb-4") do
          render UI::Notice.new(
            variant:      :warning,
            icon:         :clock,
            title:        label,
            action_label: "View #{count == 1 ? "request" : "all"}",
            action_href:  payout_requests_path
          )
        end
      end

      # ── Tab bar ──────────────────────────────────────────────────────────────

      def tab_bar
        base = { q: @query, from: @from, to: @to, view: @view }.reject { |_, v| v.blank? }
        render UI::Tabs.new do |t|
          TABS.each do |tab|
            t.tab tab[:label],
                  href:   payouts_path(base.merge(state: tab[:key])),
                  active: @state_filter.to_s == tab[:key]
          end
        end
      end

      # ── Toolbar (shared) ─────────────────────────────────────────────────────

      def toolbar_content
        return unless show_toolbar_controls?

        export_params = { state: @state_filter, q: @query, from: @from, to: @to }.reject { |_, v| v.blank? }

        form(action: payouts_path, method: "get",
             data: { controller: "filter-form", filter_form_target: "form" }) do
          input(type: "hidden", name: "view",  value: @view)
          input(type: "hidden", name: "state", value: @state_filter) if @state_filter.present?
          div(class: FILTER_SEARCH_WRAP) do
            span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
              render UI::Icon.new(:search, class: "w-full h-full")
            end
            input(type: "search", name: "q", value: @query,
                  placeholder: "Search payout code…",
                  class: FILTER_SEARCH_INPUT)
          end
        end

        div(class: "flex items-center gap-2") do
          a(href: new_payouts_export_path(export_params),
            class: "inline-flex items-center gap-[5px] px-3 h-8 border border-gray-200 rounded-[9px] " \
                   "text-[12.5px] font-medium text-gray-600 bg-white no-underline cursor-pointer " \
                   "transition-colors hover:border-gray-400 hover:text-gray-800",
            data: { turbo_frame: "modal-frame" }) do
            render UI::Icon.new(:download, class: "w-3 h-3")
            plain "Export"
          end
          render UI::FilterPopover.new(
            action:       payouts_path,
            from:         @from,
            to:           @to,
            query:        @query,
            state:        @state_filter,
            visible_keys: %w[date]
          )
          view_toggle
        end
      end

      def active_filter_chips
        base = { state: @state_filter, q: @query }.reject { |_, v| v.blank? }
        render UI::FilterActiveChips.new(
          from: @from,
          to:   @to,
          remove_hrefs: {
            date:  payouts_path(base),
            clear: payouts_path(state: @state_filter, q: @query)
          }
        )
      end

      def view_toggle
        base = { q: @query, state: @state_filter, from: @from, to: @to }.reject { |_, v| v.blank? }

        div(class: "flex items-center bg-gray-100 p-[3px] rounded-[10px] gap-[2px]") do
          [ [ :list, "list" ], [ :grid, "grid" ] ].each do |(icon_name, view_val)|
            active = @view == view_val
            attrs  = { href: payouts_path(base.merge(view: view_val)),
                       class: "flex items-center justify-center w-[30px] h-[30px] rounded-[8px] transition-all" }
            if active
              attrs[:class] += " bg-white text-gray-800"
              attrs[:style]  = "box-shadow:0 1px 3px rgba(0,0,0,0.10),0 1px 2px rgba(0,0,0,0.06)"
            else
              attrs[:class] += " text-gray-400 hover:text-gray-600"
            end
            a(**attrs) { render UI::Icon.new(icon_name, class: "w-[13px] h-[13px]") }
          end
        end
      end

      # ── Grid view ─────────────────────────────────────────────────────────────

      def payouts_grid_section
        div(class: "#{SURFACE_CARD} mb-4") do
          div(class: "flex items-center justify-between px-5 py-3.5") do
            toolbar_content
          end
          active_filter_chips
        end

        if @payouts.empty?
          div(class: "flex flex-col items-center justify-center text-center py-16") do
            div(class: "w-12 h-12 rounded-2xl icon-brand flex items-center justify-center mb-3") do
              span(class: "flex w-6 h-6") { render UI::Icon.new(:trending_up, class: "w-full h-full") }
            end
            p(class: "#{TYPE_BODY_MD} mb-1") { plain "No payouts found" }
            p(class: TYPE_CAPTION) { plain empty_message }
          end
        else
          div(class: "grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3") do
            @payouts.each { |p| payout_grid_card(p) }
          end
          if @pagy && @pagy.pages > 1
            render UI::Pagination.new(pagy: @pagy, class: "mt-4")
          end
        end
      end

      def payout_grid_card(p)
        a(href: payout_path(p),
          class: "group block #{SURFACE_CARD} p-5 no-underline #{CARD_HOVER}") do
          div(class: "flex items-start justify-between mb-4") do
            div(class: "w-10 h-10 rounded-xl icon-brand flex items-center justify-center flex-shrink-0") do
              span(class: "flex w-5 h-5") { render UI::Icon.new(:trending_up, class: "w-full h-full") }
            end
            render UI::StatusBadge.new(status: p.state)
          end

          p(class: "text-[20px] font-bold text-gray-900 tabular-nums leading-tight mb-1") do
            plain p.formatted_expected_net
          end
          p(class: "#{TYPE_CAPTION} mb-4") { plain p.period_label }

          div(class: "flex items-center justify-between pt-3 border-t border-gray-50") do
            div do
              p(class: "text-[10.5px] text-gray-400 font-medium uppercase tracking-wide") { plain "Dispatched" }
              p(class: TYPE_BODY_MD) { plain p.bank_dispatched_at ? fmt_date(p.bank_dispatched_at) : "—" }
            end
            span(class: "flex w-[13px] h-[13px] text-gray-300 flex-shrink-0 " \
                        "group-hover:text-gray-500 group-hover:translate-x-[2px] transition-all") do
              render UI::Icon.new(:chev_right, class: "w-full h-full")
            end
          end
        end
      end

      # ── List view ─────────────────────────────────────────────────────────────

      def payouts_list_section
        offset = @pagy ? @pagy.offset : 0

        render UI::Datatable.new(records: @payouts, pagy: @pagy,
                                 empty_message: empty_message) do |t|
          t.header     { toolbar_content }
          t.sub_header { active_filter_chips }

          t.column("#", class: "text-gray-400 tabular-nums text-right w-8") do |_, i|
            plain((offset + i + 1).to_s)
          end
          t.column("Ref") { |p| span(class: TYPE_MONO) { plain p.settlement_code.first(16) } }
          t.column("Period")                                                   { |p| plain p.period_label }
          t.column("Net amount", class: "text-right tabular-nums font-medium") { |p| plain p.formatted_expected_net }
          t.column("Status")                                                   { |p| render UI::StatusBadge.new(status: p.state) }
          t.column("Dispatched")                                               { |p| plain p.bank_dispatched_at ? fmt_date(p.bank_dispatched_at) : "—" }

          t.actions do |p|
            a(href: payout_path(p), class: DROPDOWN_ITEM) do
              render UI::Icon.new(:eye, class: ICON_SM)
              plain "View"
            end
          end
        end
      end

      def empty_message
        case @state_filter
        when "settled"           then "No queued payouts."
        when "awaiting_approval" then "No payouts pending dispatch."
        when "dispatched"        then "No dispatched payouts."
        when "reconciled"        then "No confirmed payouts."
        when "dispatch_rejected" then "No failed payouts."
        else                          "Payouts will appear here once disbursements are scheduled."
        end
      end

      def show_toolbar_controls?
        filters_active? || (@pagy && @pagy.count > 0)
      end

      def filters_active?
        [@state_filter, @query, @from, @to].any?(&:present?)
      end
    end
  end
end
