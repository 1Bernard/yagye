# frozen_string_literal: true

module Payments
  module Reserves
    class ExportModalView < ApplicationComponent
      ALL_COLUMNS = [
        "Payment ID", "Reference", "Amount (GHS)",
        "Status", "Held on", "Release date", "Released on", "Drawn on"
      ].freeze

      def initialize(from: nil, to: nil, query: nil)
        @from  = from
        @to    = to
        @query = query
      end

      def view_template
        render UI::ExportModal.new(
          title:            "Export reserve holds",
          form_action:      reserves_exports_create_path,
          columns:          ALL_COLUMNS,
          date_label:       "Date range (held on date)",
          hidden_fields:    { q: @query, from: @from, to: @to },
          from:             @from,
          to:               @to,
          has_active_filter: [@from, @to].any?(&:present?)
        )
      end
    end
  end
end
