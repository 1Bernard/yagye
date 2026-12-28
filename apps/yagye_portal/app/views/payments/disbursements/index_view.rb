# frozen_string_literal: true

module Payments
  module Disbursements
    class IndexView < ApplicationComponent
      include UI::Theme

      STATUS_OPTIONS = [
        ["All statuses", ""],
        ["Paid",         "paid"],
        ["Scheduled",    "scheduled"],
        ["Failed",       "failed"],
        ["Returned",     "returned"]
      ].freeze

      def initialize(disbursements:, pagy:, query: nil, state_filter: nil, stats: {}, recipients: [])
        @disbursements = disbursements
        @pagy          = pagy
        @query         = query
        @state_filter  = state_filter
        @stats         = stats
        @recipients    = recipients
      end

      def view_template
        render Layout::Shell.new(
          active_nav:  :disbursements,
          title:       "Disbursements",
          breadcrumbs: [ { label: "Disbursements" } ]
        ) do
          render UI::PageHeader.new(
            title:    "Disbursements",
            subtitle: "Funds sent directly to third-party recipients."
          ) do
            if policy(PortalPayout).create? && current_user.merchant_user? && @recipients.any?
              render UI::Button.new(variant: :primary, href: new_disbursement_path,
                                   data: { turbo_frame: "drawer-frame" }) do
                render UI::Icon.new(:plus, class: ICON_SM)
                plain "New disbursement"
              end
            end
          end

          stat_band
          disbursements_table
          render UI::Pagination.new(@pagy) if @pagy.pages > 1
        end
      end

      private

      def stat_band
        cur             = @stats[:currency] || "GHS"
        total_paid      = @stats[:total_paid].to_i
        total_fees_paid = @stats[:total_fees_paid].to_i
        in_flight       = @stats[:in_flight].to_i
        failed_30d      = @stats[:failed_30d].to_i

        render UI::Grid.new(columns: 4) do
          stat_cell("Total paid",   format_money(total_paid, currency: cur),      sub: "Successfully disbursed")
          stat_cell("Fees paid",    format_money(total_fees_paid, currency: cur), sub: "Disbursement fees charged")
          stat_cell("In-flight",    in_flight.to_s,                               sub: "Pending dispatch")
          stat_cell("Failed (30d)", failed_30d.to_s, sub: failed_30d.zero? ? "No failures" : "In last 30 days")
        end
      end

      def disbursements_table
        render UI::Datatable.new(
          records:       @disbursements,
          pagy:          @pagy,
          empty_message: "No disbursements found."
        ) do |t|
          t.header     { toolbar_content }
          t.sub_header { active_filter_chips }

          t.column("Ref") { |d| span(class: "font-mono text-xs text-gray-700") { plain d.payout_code.first(16) } }
          t.column("Recipient") { |d| plain d.recipient_name.to_s.presence || "—" }
          t.column("Amount") { |d| plain d.formatted_amount }
          t.column("Fee") { |d| plain d.fee_amount > 0 ? d.formatted_fee_amount : "—" }
          t.column("Kind") do |d|
            kind = d.destination_type == "bank" ? "Bank" : "Mobile Money"
            cls  = d.destination_type == "bank" ? STATUS_NEUTRAL : STATUS_INFO
            span(class: "#{cls} #{BADGE}") { plain kind }
          end
          t.column("Status") { |d| render UI::StatusBadge.new(status: d.state) }
          t.column("Date")   { |d| plain d.last_applied_at&.strftime("%d %b %Y") || "—" }

          t.actions do |d|
            a(href: disbursement_path(d.payout_code), class: DROPDOWN_ITEM) do
              render UI::Icon.new(:eye, class: ICON_SM)
              plain "View"
            end
          end
        end
      end

      def toolbar_content
        return unless show_toolbar_controls?

        div(class: "flex items-center gap-3 w-full") do
          form(action: disbursements_path, method: "get",
               data: { controller: "filter-form", filter_form_target: "form" }) do
            input(type: "hidden", name: "state", value: @state_filter) if @state_filter.present?
            div(class: FILTER_SEARCH_WRAP) do
              span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
                render UI::Icon.new(:search, class: "w-full h-full")
              end
              input(type: "search", name: "q", value: @query,
                    placeholder: "Search by ref or recipient…",
                    class: FILTER_SEARCH_INPUT)
            end
          end

          div(class: "flex items-center gap-2 ml-auto flex-shrink-0") do
            render UI::FilterPopover.new(
              action:            disbursements_path,
              query:             @query,
              visible_keys:      [],
              custom_attributes: [
                {
                  key:     "state",
                  label:   "Status",
                  icon:    :activity,
                  value:   @state_filter,
                  options: STATUS_OPTIONS
                }
              ]
            )

            a(href: new_disbursements_export_path(state: @state_filter, q: @query),
              class: "inline-flex items-center gap-[5px] px-3 h-8 border border-gray-200 rounded-[9px] " \
                     "text-[12.5px] font-medium text-gray-600 bg-white hover:border-gray-400 no-underline transition-colors",
              data: { turbo_frame: "modal-frame" }) do
              render UI::Icon.new(:download, class: "w-3 h-3")
              plain "Export"
            end
          end
        end
      end

      def active_filter_chips
        chips = []
        base  = { q: @query }.compact_blank

        if @state_filter.present?
          label = STATUS_OPTIONS.find { |_, v| v == @state_filter }&.first || @state_filter.humanize
          chips << { label: "Status", value: label, remove_path: disbursements_path(base) }
        end

        return if chips.empty?
        render UI::FilterActiveChips.new(chips: chips, clear_path: disbursements_path(base))
      end

      def show_toolbar_controls?
        filters_active? || records_exist?
      end

      def filters_active?
        [@query, @state_filter].any?(&:present?)
      end

      def records_exist?
        @pagy.count > 0
      end
    end
  end
end
