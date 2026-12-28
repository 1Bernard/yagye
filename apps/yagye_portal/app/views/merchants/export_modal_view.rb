# frozen_string_literal: true

module Merchants
  class ExportModalView < ApplicationComponent
    ALL_COLUMNS = [
      "Business name", "Merchant code", "Country", "Status", "Applied", "Industry"
    ].freeze

    def initialize(status: nil, country: nil, mode: nil, from: nil, to: nil, query: nil)
      @status  = status
      @country = country
      @mode    = mode
      @from    = from
      @to      = to
      @query   = query
    end

    def view_template
      render UI::ExportModal.new(
        title:            "Export merchants",
        form_action:      merchants_exports_create_path,
        columns:          ALL_COLUMNS,
        date_label:       "Date range (applied date)",
        hidden_fields:    { status: @status, country: @country, mode: @mode,
                            q: @query, from: @from, to: @to },
        from:             @from,
        to:               @to,
        has_active_filter: [@from, @to].any?(&:present?)
      )
    end
  end
end
