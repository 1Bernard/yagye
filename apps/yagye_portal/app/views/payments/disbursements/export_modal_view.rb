# frozen_string_literal: true

module Payments
  module Disbursements
    class ExportModalView < ApplicationComponent
      ALL_COLUMNS = [
        "Ref", "Recipient", "Amount (GHS)", "Fee (GHS)", "Kind", "Status", "Date"
      ].freeze

      def initialize(state: nil, query: nil, from: nil, to: nil)
        @state = state
        @query = query
        @from  = from
        @to    = to
      end

      def view_template
        render UI::ExportModal.new(
          title:            "Export disbursements",
          form_action:      disbursements_exports_create_path,
          columns:          ALL_COLUMNS,
          date_label:       "Date range (disbursement date)",
          hidden_fields:    { state: @state, q: @query, from: @from, to: @to },
          from:             @from,
          to:               @to,
          has_active_filter: [@state, @query, @from, @to].any?(&:present?)
        )
      end
    end
  end
end
