# frozen_string_literal: true

module Payments
  module Reconciliation
    class IndexView < ApplicationComponent
      include UI::Theme

      # left = Yagye payment attempts, right = PSP settlement report lines.
      # missing_on_right: Yagye has it, PSP report doesn't → PSP is missing the line.
      # missing_on_left:  PSP report has it, Yagye doesn't → Yagye's ledger is missing the record.
      CLASSIFICATION_LABELS = {
        "missing_on_right"    => "Missing on PSP",
        "missing_on_left"     => "Missing on ledger",
        "amount_mismatch"     => "Amount mismatch",
        "duplicate_on_left"   => "Duplicate on ledger",
        "duplicate_on_right"  => "Duplicate on PSP",
        "timing_difference"   => "Timing difference",
        "fee_discrepancy"     => "Fee discrepancy",
        "currency_mismatch"   => "Currency mismatch",
        "unknown"             => "Unknown"
      }.freeze

      def initialize(breaks:, all_breaks: nil, pagy: nil, query: nil, provider_filter: nil,
                     state_filter: nil, severity_filter: nil, from: nil, to: nil)
        @breaks          = breaks
        @all_breaks      = all_breaks || breaks
        @pagy            = pagy
        @query           = query
        @provider_filter = provider_filter
        @state_filter    = state_filter
        @severity_filter = severity_filter
        @from            = from
        @to              = to
      end

      def view_template
        render Layout::Shell.new(
          active_nav:  :reconciliation,
          title:       "Reconciliation",
          breadcrumbs: [ { label: "Reconciliation" } ]
        ) do
          render UI::PageHeader.new(
            title:    "Reconciliation breaks",
            subtitle: "Discrepancies between Yagye ledger records and PSP settlement reports."
          ) do
            if can?(:upload_report?, :reconciliation)
              render UI::Button.new(variant: :primary,
                                   href: reconciliation_upload_report_modal_path,
                                   data: { turbo_frame: "drawer-frame" }) do
                render UI::Icon.new(:upload, class: ICON_SM)
                plain "Upload MNO report"
              end
            end
          end
          stat_band
          provider_tabs
          breaks_table
        end
      end

      private

      def stat_band
        open      = @all_breaks.reject { |b| %w[resolved written_off].include?(b["state"]) }
        critical  = @all_breaks.select { |b| b["severity"] == "critical" && b["state"] != "resolved" }
        overdue   = @all_breaks.select { |b| sla_overdue?(b) }
        resolved  = @all_breaks.select { |b| b["state"] == "resolved" }

        render UI::Grid.new(columns: 4) do
          stat_cell("Open breaks", open.size.to_s,     sub: "Awaiting investigation or triage")
          stat_cell("Critical",    critical.size.to_s, sub: critical.empty? ? "No critical breaks" : "High-severity variance")
          stat_cell("SLA overdue", overdue.size.to_s,  sub: overdue.empty? ? "All within SLA target" : "Past resolution deadline")
          stat_cell("Resolved",    resolved.size.to_s, sub: "Closed reconciliation breaks")
        end
      end

      def provider_tabs
        all_providers = @all_breaks.map { |b| b["provider_code"] }.compact.uniq.sort
        return if all_providers.empty?

        render UI::Tabs.new do |t|
          t.tab "All providers",
                href:   reconciliation_path(q: @query, state: @state_filter,
                                            severity: @severity_filter, from: @from, to: @to),
                active: @provider_filter.nil?
          all_providers.each do |code|
            count = @provider_filter.nil? ? @all_breaks.count { |b| b["provider_code"] == code } : nil
            t.tab code.upcase,
                  href:   reconciliation_path(provider: code, q: @query, state: @state_filter,
                                              severity: @severity_filter, from: @from, to: @to),
                  active: @provider_filter == code,
                  count:  count
          end
        end
      end

      def breaks_table
        render UI::Datatable.new(records: @breaks, pagy: @pagy,
                                 empty_message: "No reconciliation breaks detected.") do |t|
          t.header { toolbar_content }
          t.sub_header { active_filter_chips }

          offset = @pagy ? @pagy.offset : 0
          t.column("#", class: "text-gray-400 tabular-nums text-right w-8") do |_, i|
            plain((offset + i + 1).to_s)
          end

          t.column("Provider") do |b|
            code = b["provider_code"].to_s
            name = b["provider_name"].to_s
            if code.present?
              div do
                span(class: "block text-[12px] font-mono font-semibold text-gray-700") { plain code.upcase }
                span(class: "block text-[11px] text-gray-400 mt-px") { plain name } if name.present?
              end
            else
              span(class: "text-[11px] text-gray-400") { plain "—" }
            end
          end

          t.column("Merchant") do |b|
            code  = b["merchant_code"].to_s
            name  = b["merchant_name"].to_s.presence || PortalMerchant.display_name_for(code)
            short = PortalMerchant.short_code(code)
            if name.present? || code.present?
              div do
                span(class: "block text-[13px] font-medium text-gray-800") { plain name.presence || short }
                if name.present? && name != code
                  span(class: "block text-[11px] font-mono text-gray-400 mt-px", title: code) { plain short }
                end
              end
            else
              span(class: "text-[11px] text-gray-400") { plain "—" }
            end
          end

          t.column("Break ID") do |b|
            code(class: TYPE_MONO) { plain b["id"].to_s }
          end

          t.column("Classification") do |b|
            label = CLASSIFICATION_LABELS[b["classification"]] || b["classification"]&.humanize || "—"
            span(class: TYPE_BODY_MD) { plain label }
          end

          t.column("Severity") do |b|
            render UI::StatusBadge.new(b["severity"].presence || "low")
          end

          t.column("Difference", class: "text-right tabular-nums") do |b|
            diff = b["difference"].to_i
            color = diff < 0 ? "text-red-600" : "text-green-600"
            currency = b["currency"] || "GHS"
            span(class: "text-[13px] font-semibold #{color}") do
              plain format_money_diff(diff, currency: currency)
            end
          end

          t.column("Status") do |b|
            render UI::StatusBadge.new(b["state"].presence || "detected")
          end

          t.column("SLA") do |b|
            if b["sla_due_at"].present? && b["state"] != "resolved"
              due = Time.parse(b["sla_due_at"]) rescue nil
              if due
                days = (due.to_date - Date.current).to_i
                if days < 0
                  cls, label = STATUS_FAILED, "Overdue"
                else
                  date_str  = due.strftime("%-d %b")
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

          t.column("Detected") do |b|
            plain fmt_date(b["detected_at"] ? Time.parse(b["detected_at"]) : nil)
          end

          t.actions do |b|
            a(href: reconciliation_break_path(b["id"]), class: DROPDOWN_ITEM) do
              render UI::Icon.new(:eye, class: ICON_SM)
              plain "View"
            end
          end
        end
      end

      # ── Toolbar ─────────────────────────────────────────────────────────────

      RECON_STATES = [
        [ "All states",    ""              ],
        [ "Detected",      "detected"      ],
        [ "Triaged",       "triaged"       ],
        [ "Assigned",      "assigned"      ],
        [ "Investigating", "investigating" ],
        [ "Escalated",     "escalated"     ],
        [ "Resolved",      "resolved"      ],
        [ "Written off",   "written_off"   ]
      ].freeze

      RECON_SEVERITIES = [
        [ "All severities", ""         ],
        [ "Critical",       "critical" ],
        [ "High",           "high"     ],
        [ "Medium",         "medium"   ],
        [ "Low",            "low"      ]
      ].freeze

      SELECT_CLASS = "h-8 border border-gray-200 rounded-[9px] px-3 text-[12.5px] font-medium " \
                     "text-gray-600 bg-white cursor-pointer transition-colors " \
                     "hover:border-gray-400 focus:outline-none focus:border-gray-400"

      def toolbar_content
        return unless show_toolbar_controls?

        form(action: reconciliation_path, method: "get",
             data: { controller: "filter-form", filter_form_target: "form" }) do
          div(class: FILTER_SEARCH_WRAP) do
            span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
              render UI::Icon.new(:search, class: "w-full h-full")
            end
            input(type: "search", name: "q", value: @query,
                  placeholder: "Search break ID, provider, merchant…",
                  class: FILTER_SEARCH_INPUT)
          end
        end

        div(class: "flex items-center gap-2") do
          state_select
          severity_select

          a(href: new_reconciliation_export_path(provider: @provider_filter, state: @state_filter,
                                                  severity: @severity_filter, q: @query,
                                                  from: @from, to: @to),
            class: "inline-flex items-center gap-[5px] px-3 h-8 border border-gray-200 rounded-[9px] " \
                   "text-[12.5px] font-medium text-gray-600 bg-white cursor-pointer transition-colors " \
                   "hover:border-gray-400 hover:text-gray-800 no-underline",
            data: { turbo_frame: "modal-frame" }) do
            render UI::Icon.new(:download, class: "w-3 h-3")
            plain "Export"
          end

          render UI::FilterPopover.new(
            base_path:    reconciliation_path,
            from:         @from,
            to:           @to,
            query:        @query,
            provider:     @provider_filter,
            state:        @state_filter,
            severity:     @severity_filter,
            visible_keys: %w[date]
          )
        end
      end

      def state_select
        form(action: reconciliation_path, method: "get",
             data: { controller: "filter-form", filter_form_target: "form" }) do
          carry_through_hidden_inputs(except: "state")
          select(name: "state", class: SELECT_CLASS,
                 data: { action: "change->filter-form#submit" }) do
            RECON_STATES.each do |(label, value)|
              option(value: value, selected: (value == @state_filter.to_s || (value == "" && @state_filter.blank?)) || nil) do
                plain label
              end
            end
          end
        end
      end

      def severity_select
        form(action: reconciliation_path, method: "get",
             data: { controller: "filter-form", filter_form_target: "form" }) do
          carry_through_hidden_inputs(except: "severity")
          select(name: "severity", class: SELECT_CLASS,
                 data: { action: "change->filter-form#submit" }) do
            RECON_SEVERITIES.each do |(label, value)|
              option(value: value, selected: (value == @severity_filter.to_s || (value == "" && @severity_filter.blank?)) || nil) do
                plain label
              end
            end
          end
        end
      end

      def carry_through_hidden_inputs(except:)
        input(type: "hidden", name: "q",        value: @query)           if @query.present?
        input(type: "hidden", name: "provider",  value: @provider_filter) if @provider_filter.present?
        input(type: "hidden", name: "state",     value: @state_filter)    if @state_filter.present?    && except != "state"
        input(type: "hidden", name: "severity",  value: @severity_filter) if @severity_filter.present? && except != "severity"
        input(type: "hidden", name: "from",      value: @from)            if @from.present?
        input(type: "hidden", name: "to",        value: @to)              if @to.present?
      end

      def active_filter_chips
        chips = []
        base_all = { q: @query, provider: @provider_filter,
                     state: @state_filter, severity: @severity_filter,
                     from: @from, to: @to }.compact_blank

        if @state_filter.present?
          chips << { label: "State", value: @state_filter.humanize,
                     remove_path: reconciliation_path(base_all.except(:state)) }
        end
        if @severity_filter.present?
          chips << { label: "Severity", value: @severity_filter.humanize,
                     remove_path: reconciliation_path(base_all.except(:severity)) }
        end
        if @from.present? || @to.present?
          chips << { label: "Date", value: [ @from, @to ].compact.join(" – "),
                     remove_path: reconciliation_path(base_all.except(:from, :to)) }
        end
        return if chips.empty?

        clear_base = base_all.except(:state, :severity, :from, :to)
        render UI::FilterActiveChips.new(chips: chips, clear_path: reconciliation_path(clear_base))
      end

      def sla_overdue?(b)
        return false unless b["sla_due_at"].present? && b["state"] != "resolved"
        Time.parse(b["sla_due_at"]) < Time.current
      rescue ArgumentError, TypeError
        false
      end

      def show_toolbar_controls?
        filters_active? || (@pagy && @pagy.count > 0)
      end

      def filters_active?
        [@provider_filter, @state_filter, @severity_filter, @query, @from, @to].any?(&:present?)
      end
    end
  end
end
