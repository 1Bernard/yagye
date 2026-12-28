# frozen_string_literal: true

module Payments
  module Payouts
    class ExportModalView < ApplicationComponent
      ALL_COLUMNS = [
        "Reference", "Period start", "Period end",
        "Net (GHS)", "Currency", "Status", "Dispatched"
      ].freeze

      def initialize(state: nil, from: nil, to: nil, query: nil)
        @state = state
        @from  = from
        @to    = to
        @query = query
      end

      def view_template
        render UI::ExportModal.new(
          title:            "Export payouts",
          form_action:      payouts_exports_create_path,
          columns:          ALL_COLUMNS,
          date_label:       "Date range (dispatch date)",
          hidden_fields:    { state: @state, q: @query, from: @from, to: @to },
          from:             @from,
          to:               @to,
          has_active_filter: [@from, @to].any?(&:present?)
        )
      end
    end
  end
end
