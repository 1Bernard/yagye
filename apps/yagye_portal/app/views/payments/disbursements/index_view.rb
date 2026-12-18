# frozen_string_literal: true

module Payments
  module Disbursements
    class IndexView < ApplicationComponent
      include UI::Theme

      def initialize(disbursements:, pagy:, state_filter: nil, stats: {}, recipients: [])
        @disbursements = disbursements
        @pagy          = pagy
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
        if @state_filter.present?
          div(class: "flex items-center gap-2 mb-3") do
            span(class: TYPE_CAPTION) { plain "Filtered: #{@state_filter}" }
            a(href: disbursements_path, class: "text-xs text-gray-400 hover:text-gray-600 underline") do
              plain "clear"
            end
          end
        end

        render UI::Datatable.new(
          records:       @disbursements,
          empty_message: "No disbursements found."
        ) do |t|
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

    end
  end
end
