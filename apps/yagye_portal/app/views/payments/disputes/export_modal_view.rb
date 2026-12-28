# frozen_string_literal: true

module Payments
  module Disputes
    class ExportModalView < ApplicationComponent
      ALL_COLUMNS = [
        "Reference", "Payment Reference", "Amount (GHS)", "Currency",
        "Reason", "Status", "Opened", "Network Deadline", "Resolved At"
      ].freeze

      PII_COLUMN_KEYS = ["Customer MSISDN"].freeze

      def initialize(tab: nil, reason: nil, from: nil, to: nil, mode: nil, can_view_pii: false)
        @tab          = tab
        @reason       = reason
        @from         = from
        @to           = to
        @mode         = mode
        @can_view_pii = can_view_pii
      end

      def view_template
        render UI::ExportModal.new(
          title:            "Export disputes",
          form_action:      disputes_exports_path,
          columns:          ALL_COLUMNS,
          extra_columns:    @can_view_pii ? PII_COLUMN_KEYS : [],
          hidden_fields:    { tab: @tab, reason: @reason, from: @from, to: @to, mode: @mode },
          from:             @from,
          to:               @to,
          has_active_filter: [@from, @to, @reason].any?(&:present?)
        )
      end
    end
  end
end
