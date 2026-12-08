# frozen_string_literal: true

module Payments
  module Settlements
    class IndexView < ApplicationComponent
      include UI::Theme

      def initialize(settlements:, pagy:, state_filter: nil, mode_filter: nil,
                     query: nil, from: nil, to: nil, stats: {}, ops_dashboard: {})
        @settlements   = settlements
        @pagy          = pagy
        @state_filter  = state_filter
        @mode_filter   = mode_filter
        @query         = query
        @from          = from
        @to            = to
        @stats         = stats
        @ops_dashboard = ops_dashboard
      end

      def view_template
        mtd = @stats[:settled_mtd].to_i
        subtitle = mtd > 0 ? "#{format_money(mtd)} settled this month" \
                           : "Period-based reconciliation of funds owed to your account."

        render Layout::Shell.new(
          active_nav:  :settlements,
          title:       "Settlements",
          breadcrumbs: [ { label: "Settlements" } ]
        ) do
          render UI::PageHeader.new(title: "Settlements", subtitle: subtitle) do
            mode_segmented_control if current_user&.internal_staff?
          end
          ops_strip if @ops_dashboard.any?
          state_tabs
          settlements_table
        end
      end

      private

      # ── Ops KPI cards (internal only) ─────────────────────────────────────────

      def ops_strip
        mode_key = (@mode_filter == "all" || @mode_filter.blank?) ? nil : @mode_filter

        float_balances       = Array(@ops_dashboard["float_balances"])
        merchant_payables    = Array(@ops_dashboard["merchant_payables"])
        failed_disbursements = Array(@ops_dashboard["failed_disbursements"])

        if mode_key
          float_balances       = float_balances.select { |f| f["mode"] == mode_key }
          merchant_payables    = merchant_payables.select { |p| p["mode"] == mode_key }
          failed_disbursements = failed_disbursements.select { |d| d["mode"] == mode_key }
        end

        failed_count = failed_disbursements.size

        payable_by_ccy = merchant_payables
          .group_by { |p| p["currency"] }
          .transform_values { |ps| ps.sum { |p| p["balance"].to_i } }
          .select { |_, v| v > 0 }

        float_by_ccy = float_balances
          .group_by { |f| f["currency"] }
          .transform_values { |fs| fs.sum { |f| f["balance"].to_i } }
          .select { |_, v| v > 0 }

        div(class: "grid grid-cols-3 gap-4 mb-6") do
          ops_payable_card(payable_by_ccy)
          ops_float_card(float_by_ccy)
          ops_failed_card(failed_count)
        end
      end

      def ops_payable_card(by_ccy)
        primary_ccy, primary_amt = by_ccy.max_by { |_, v| v }
        others = by_ccy.size - 1
        val  = primary_amt ? format_money(primary_amt, currency: primary_ccy) : "—"
        sub  = if primary_amt && others > 0
          "+ #{others} more #{others == 1 ? 'currency' : 'currencies'}"
        elsif !primary_amt
          "No outstanding payables"
        end
        ops_kpi_card(label: "Merchant Payables", value: val, icon: :wallet,
                     color: BRAND, tint: TINT_BRAND, sub: sub)
      end

      def ops_float_card(by_ccy)
        primary_ccy, primary_amt = by_ccy.max_by { |_, v| v }
        others = by_ccy.size - 1
        val  = primary_amt ? format_money(primary_amt, currency: primary_ccy) : "—"
        sub  = if primary_amt && others > 0
          "+ #{others} more #{others == 1 ? 'currency' : 'currencies'}"
        elsif !primary_amt
          "No positive float"
        end
        ops_kpi_card(label: "Provider Float", value: val, icon: :bank,
                     color: GREEN, tint: TINT_GREEN, sub: sub)
      end

      def ops_failed_card(count)
        alert = count > 0
        ops_kpi_card(label: "Failed Disbursements", value: count.to_s, icon: :alert_triangle,
                     color: alert ? RED : GREEN, tint: alert ? TINT_RED : TINT_GREEN,
                     sub: alert ? "Requires attention" : "All clear")
      end

      def ops_kpi_card(label:, value:, icon:, color:, tint:, sub: nil)
        stat_cell(label, value, sub: sub)
      end

      # ── Mode segmented pill toggle (ops only, placed in page header) ──────────

      def mode_segmented_control
        active_mode = @mode_filter.presence || "live"
        base = { q: @query, state: @state_filter, from: @from, to: @to }.reject { |_, v| v.blank? }
        options = [
          [ "Live",       "live",       "#16a34a" ],
          [ "Simulation", "simulation", "#d97706" ],
          [ "All modes",  "all",        nil ]
        ]

        div(class: "inline-flex items-center bg-gray-100 p-[3px] rounded-[10px] gap-[2px]") do
          options.each do |(label, val, dot_color)|
            active = active_mode == val
            cls = "inline-flex items-center gap-1.5 px-3 h-7 rounded-[8px] text-[12px] font-semibold no-underline transition-all "
            if active
              cls += "bg-white text-gray-900 shadow-sm"
            else
              cls += "text-gray-500 hover:text-gray-800"
            end
            a(href: settlements_path(base.merge(mode: val)), class: cls) do
              if dot_color
                span(style: "width:6px;height:6px;border-radius:50%;background:#{dot_color};flex-shrink:0")
              end
              plain label
            end
          end
        end
      end

      def settlements_table
        grouped = @settlements.group_by { |s| [s.merchant_code, s.period_start, s.period_end] }

        div(class: TABLE_CARD) do
          div(class: "flex items-center justify-between px-5 py-3.5 border-b border-gray-100") do
            toolbar_content
          end

          if grouped.empty?
            div(class: "py-16 flex flex-col items-center gap-2") do
              span(class: "w-7 h-7 text-gray-300") { render UI::Icon.new(:layers, class: "w-full h-full") }
              p(class: "text-[13px] font-medium text-gray-500 mt-1") { plain empty_message }
            end
          else
            table(class: "w-full border-collapse") do
              thead { settlement_group_thead }
              tbody do
                grouped.each_with_index do |((mc, _ps, _pe), batches), idx|
                  settlement_group_rows("sg#{idx}", batches)
                end
              end
            end

            render UI::Pagination.new(pagy: @pagy, class: PAGINATION_TFOOT) if @pagy
          end

          script { raw settlement_toggle_js }
        end
      end

      def settlement_group_thead
        tr(class: TABLE_HEADER) do
          th(class: "#{TABLE_TH} w-8")                             {}
          th(class: TABLE_TH)                                      { plain "Merchant" }
          th(class: TABLE_TH)                                      { plain "Period" }
          th(class: TABLE_TH)                                      { plain "Providers" }
          th(class: "#{TABLE_TH} text-right")                     { plain "Total Net" }
          th(class: TABLE_TH)                                      { plain "Status" }
          th(class: "#{TABLE_TH} w-20")                           {}
        end
      end

      def settlement_group_rows(group_id, batches)
        first      = batches.first
        code       = first.merchant_code.to_s
        raw_name   = first.respond_to?(:merchant_name) ? first.merchant_name.to_s : ""
        name       = (raw_name.present? && raw_name != code) ? raw_name : PortalMerchant.display_name_for(code)
        short      = PortalMerchant.short_code(code)
        total_net  = batches.sum(&:expected_net)
        currency   = first.currency
        states     = batches.map(&:state).uniq
        badge_state = states.one? ? states.first : "mixed"

        # ── Merchant summary row (always visible, click to expand) ───────────
        tr(
          class: "#{TABLE_ROW} cursor-pointer select-none",
          onclick: "toggleSG('#{group_id}')"
        ) do
          td(class: "#{TABLE_CELL} w-8 pl-5 pr-1") do
            span(id: "ic#{group_id}", class: "inline-block transition-transform duration-150 text-gray-400") do
              render UI::Icon.new(:chev, class: "w-3.5 h-3.5 -rotate-90")
            end
          end
          td(class: TABLE_CELL) do
            if name.present?
              span(class: "text-[13px] font-medium text-gray-800") { plain name }
              span(class: "block text-[11px] text-gray-400 font-mono mt-px", title: code) { plain short }
            else
              span(class: "text-[13px] text-gray-500 italic") { plain "Unknown merchant" }
              span(class: "block text-[11px] text-gray-400 font-mono mt-px") { plain short }
            end
          end
          td(class: TABLE_CELL) { plain first.period_label }
          td(class: TABLE_CELL) do
            span(class: "text-[12px] text-gray-500") do
              plain "#{batches.size} #{batches.size == 1 ? 'provider' : 'providers'}"
            end
          end
          td(class: "#{TABLE_CELL} text-right") do
            span(class: "text-[13px] font-semibold tabular-nums text-gray-900") do
              plain format_money(total_net, currency: currency)
            end
          end
          td(class: TABLE_CELL) { render UI::StatusBadge.new(status: badge_state) }
          td(class: TABLE_CELL) {}
        end

        # ── Provider sub-rows (hidden by default) ────────────────────────────
        batches.each do |s|
          ref = s.settlement_code.to_s.then do |c|
            c.match?(/\A[0-9a-f]{8}-[0-9a-f]{4}-/i) ? "#{c.first(8)}…" : c
          end

          tr(
            class: "hidden border-b border-gray-50 bg-gray-50/50 hover:bg-gray-100/40 transition-colors",
            data: { sg: group_id }
          ) do
            td(class: "pl-6 py-2.5") do
              span(class: "block w-3 h-4 border-l-2 border-b-2 border-gray-200 rounded-bl ml-3")
            end
            td(class: "px-4 py-2.5") do
              span(class: "text-[12.5px] font-medium text-gray-700") { plain s.provider_name }
              span(class: "block font-mono text-[11px] text-gray-400 mt-px") { plain ref }
            end
            td(class: "px-4 py-2.5") do
              mode_cls = case s.mode
              when "live"    then "text-green-700 bg-green-50"
              when "sandbox" then "text-amber-700 bg-amber-50"
              else                "text-gray-500 bg-gray-100"
              end
              span(class: "inline-flex items-center px-[5px] py-px rounded text-[10px] font-semibold capitalize #{mode_cls}") do
                plain s.mode
              end
            end
            td(class: "px-4 py-2.5 text-right") do
              span(class: "text-[12.5px] font-semibold tabular-nums text-gray-800") { plain s.formatted_expected_net }
              if s.reported_net
                v   = s.variance.to_i
                cls = v < 0 ? "text-red-600" : (v > 0 ? "text-green-600" : "text-gray-400")
                span(class: "block text-[11px] tabular-nums #{cls} mt-px") do
                  plain(v == 0 ? "matched" : "#{v > 0 ? '+' : ''}#{format_money(v.abs, currency: s.currency)} var.")
                end
              end
            end
            td(class: "px-4 py-2.5") { render UI::StatusBadge.new(status: s.state) }
            td(class: "px-4 py-2.5 text-[12px] text-gray-400") { plain fmt_date(s.value_date) }
            td(class: "px-4 py-2.5 text-right pr-5") do
              a(href: settlement_path(s),
                class: "text-[11.5px] font-medium text-blue-600 hover:text-blue-800 no-underline") do
                plain "View →"
              end
            end
          end
        end
      end

      def settlement_toggle_js
        <<~JS
          function toggleSG(id) {
            document.querySelectorAll('[data-sg="' + id + '"]').forEach(function(r) {
              r.classList.toggle('hidden');
            });
            var ic = document.getElementById('ic' + id);
            if (ic) {
              ic.style.transform = ic.style.transform === 'rotate(90deg)' ? '' : 'rotate(90deg)';
            }
          }
        JS
      end

      # ── Toolbar ───────────────────────────────────────────────────────────────

      def toolbar_content
        filter_count = [ @state_filter.present?, @from.present?, @to.present? ].count(true)

        form(action: settlements_path, method: "get",
             data: { controller: "filter-form", filter_form_target: "form" }) do
          input(type: "hidden", name: "mode", value: @mode_filter) if @mode_filter
          div(class: FILTER_SEARCH_WRAP) do
            span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
              render UI::Icon.new(:search, class: "w-full h-full")
            end
            input(type: "search", name: "q", value: @query,
                  placeholder: "Search settlement code…",
                  class: FILTER_SEARCH_INPUT)
          end
        end

        div(class: "flex items-center gap-2") do
          export_dropdown
          filter_btn(filter_count)
        end
      end

      def state_tabs
        pending    = @stats[:pending].to_i
        reconciled = @stats[:reconciled].to_i
        disputed   = @stats[:disputed].to_i

        base = { q: @query, mode: @mode_filter }.reject { |_, v| v.blank? }
        render UI::Tabs.new do |t|
          t.tab "All",        href: settlements_path(base),
                              active: @state_filter.nil?
          t.tab "Pending",    href: settlements_path(base.merge(state: "pending")),
                              active: @state_filter == "pending",
                              count: pending > 0 ? pending : nil
          t.tab "Reconciled", href: settlements_path(base.merge(state: "reconciled")),
                              active: @state_filter == "reconciled",
                              count: reconciled > 0 ? reconciled : nil
          t.tab "Disputed",   href: settlements_path(base.merge(state: "disputed")),
                              active: @state_filter == "disputed",
                              count: disputed > 0 ? disputed : nil
        end
      end

      def export_dropdown
        base = { q: @query, state: @state_filter, from: @from, to: @to, mode: @mode_filter }.reject { |_, v| v.blank? }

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
            a(href: settlements_path(base.merge(format: :csv)),  class: DROPDOWN_ITEM) do
              render UI::Icon.new(:file, class: ICON_SM)
              plain "CSV"
            end
            a(href: settlements_path(base.merge(format: :xlsx)), class: DROPDOWN_ITEM) do
              render UI::Icon.new(:file, class: ICON_SM)
              plain "Excel (.xlsx)"
            end
            a(href: settlements_path(base.merge(format: :pdf)),  class: DROPDOWN_ITEM) do
              render UI::Icon.new(:file, class: ICON_SM)
              plain "PDF"
            end
          end
        end
      end

      def filter_btn(filter_count)
        a(href: filter_settlements_path(q: @query, state: @state_filter, from: @from, to: @to, mode: @mode_filter),
          class: "inline-flex items-center gap-[5px] px-3 h-8 border rounded-[9px] " \
                 "text-[12.5px] font-medium bg-white cursor-pointer transition-colors no-underline " \
                 "#{filter_count > 0 ? 'border-gray-400 text-gray-900' : 'border-gray-200 text-gray-600'} " \
                 "hover:border-gray-400",
          data: { turbo_frame: "drawer-frame" }) do
          render UI::Icon.new(:filter, class: "w-3 h-3")
          plain "Filters"
          if filter_count > 0
            span(class: "ml-[2px] inline-flex items-center justify-center w-4 h-4 rounded-full " \
                        "bg-[#3D47F5] text-white text-[9px] font-bold leading-none") do
              plain filter_count.to_s
            end
          end
        end
      end

      def empty_message
        @state_filter.present? ? "No settlements match that state." : "Settlements will appear here once periods close."
      end
    end
  end
end
