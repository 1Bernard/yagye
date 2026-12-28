# frozen_string_literal: true

module Payments
  module Customers
    class ExportModalView < ApplicationComponent
      ALL_COLUMNS = [
        "Ref / ID", "Name", "Email", "KYC Tier", "First seen via", "Registered"
      ].freeze

      def initialize(via: nil, kyc_tier: nil, query: nil, from: nil, to: nil)
        @via      = via
        @kyc_tier = kyc_tier
        @query    = query
        @from     = from
        @to       = to
      end

      def view_template
        render UI::ExportModal.new(
          title:            "Export customers",
          form_action:      customers_exports_create_path,
          columns:          ALL_COLUMNS,
          date_label:       "Date range (registered)",
          hidden_fields:    { via: @via, kyc_tier: @kyc_tier, q: @query, from: @from, to: @to },
          from:             @from,
          to:               @to,
          has_active_filter: [@via, @kyc_tier, @query, @from, @to].any?(&:present?)
        )
      end
    end
  end
end
