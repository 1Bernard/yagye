# frozen_string_literal: true

module Payments
  module Settlements
    class ExportModalView < ApplicationComponent
      ALL_COLUMNS = [
        "Reference", "Merchant", "Period start", "Period end",
        "Net (GHS)", "Currency", "Provider", "Mode", "Status", "Value date"
      ].freeze

      def initialize(state: nil, from: nil, to: nil, query: nil, mode: nil)
        @state = state
        @from  = from
        @to    = to
        @query = query
        @mode  = mode
      end

      def view_template
        render UI::ExportModal.new(
          title:            "Export settlements",
          form_action:      settlements_exports_create_path,
          columns:          ALL_COLUMNS,
          date_label:       "Date range (value date)",
          hidden_fields:    { state: @state, q: @query, from: @from, to: @to, mode: @mode },
          from:             @from,
          to:               @to,
          has_active_filter: [@from, @to].any?(&:present?)
        )
      end
    end
  end
end
