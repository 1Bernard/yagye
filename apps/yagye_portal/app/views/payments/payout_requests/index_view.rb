# frozen_string_literal: true

module Payments
  module PayoutRequests
    class IndexView < ApplicationComponent
      include UI::Theme

      def initialize(requests:, pagy:, stats: {})
        @requests = requests
        @pagy     = pagy
        @stats    = stats
      end

      def view_template
        render Layout::Shell.new(
          active_nav:  :payouts,
          title:       "Payout Requests",
          breadcrumbs: [
            { label: "Payouts",         href: payouts_path },
            { label: "Payout Requests" }
          ]
        ) do
          render UI::PageHeader.new(
            title:    "Payout Requests",
            subtitle: "Early payout requests submitted by merchants."
          )
          stat_band if @stats.any?
          requests_table
        end
      end

      private

      def stat_band
        render UI::Grid.new(columns: 3) do
          stat_cell("Pending Review", @stats[:pending].to_s,  sub: "Awaiting ops approval")
          stat_cell("Approved",       @stats[:approved].to_s, sub: "Cleared for disbursement")
          stat_cell("Rejected",       @stats[:rejected].to_s, sub: "Declined payout requests")
        end
      end

      def requests_table
        render UI::Datatable.new(records: @requests, pagy: @pagy,
                                 empty_message: "No payout requests yet.") do |t|
          t.column("Merchant") do |r|
            code  = r.merchant_code.to_s
            name  = PortalMerchant.display_name_for(code)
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
          t.column("Amount")    { |r| plain r.formatted_amount }
          t.column("Status")     { |r| render UI::StatusBadge.new(status: r.state) }
          t.column("Submitted") { |r| plain fmt_datetime(r.created_at) }
          t.column("Reviewed")  { |r| plain fmt_date(r.reviewed_at) }

          t.actions do |r|
            a(href: payout_request_path(r), class: DROPDOWN_ITEM) do
              render UI::Icon.new(:eye, class: ICON_SM)
              plain "Review"
            end
          end
        end
      end
    end
  end
end
