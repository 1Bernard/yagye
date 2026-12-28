# frozen_string_literal: true

module Payments
  module Reconciliation
    class ExportModalView < ApplicationComponent
      ALL_COLUMNS = [
        "Break ID", "Provider", "Merchant", "Classification",
        "Severity", "State", "Left ref", "Right ref",
        "Difference", "Currency", "Detected", "SLA due",
        "Assigned to", "Resolution"
      ].freeze

      def initialize(provider: nil, state: nil, severity: nil, from: nil, to: nil, query: nil)
        @provider = provider
        @state    = state
        @severity = severity
        @from     = from
        @to       = to
        @query    = query
      end

      def view_template
        render UI::ExportModal.new(
          title:            "Export reconciliation breaks",
          form_action:      reconciliation_exports_create_path,
          columns:          ALL_COLUMNS,
          date_label:       "Date range (detected on date)",
          hidden_fields:    { provider: @provider, state: @state, severity: @severity,
                              q: @query, from: @from, to: @to },
          from:             @from,
          to:               @to,
          has_active_filter: [@from, @to].any?(&:present?)
        )
      end
    end
  end
end
