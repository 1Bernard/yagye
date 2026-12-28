# frozen_string_literal: true

module Compliance
  module KybReviews
    class ExportModalView < ApplicationComponent
      ALL_COLUMNS = [
        "Business name", "Merchant code", "Status", "Country", "Reviewer", "Submitted"
      ].freeze

      def initialize(tab: nil, reviewer: nil, from: nil, to: nil, query: nil)
        @tab      = tab
        @reviewer = reviewer
        @from     = from
        @to       = to
        @query    = query
      end

      def view_template
        render UI::ExportModal.new(
          title:            "Export KYB applications",
          form_action:      kyb_reviews_exports_create_path,
          columns:          ALL_COLUMNS,
          date_label:       "Date range (submitted date)",
          hidden_fields:    { tab: @tab, reviewer: @reviewer, q: @query, from: @from, to: @to },
          from:             @from,
          to:               @to,
          has_active_filter: [@from, @to].any?(&:present?)
        )
      end
    end
  end
end
