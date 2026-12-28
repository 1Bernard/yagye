# frozen_string_literal: true

module Payments
  class ExportModalView < ApplicationComponent
    ALL_COLUMNS = [
      "Reference", "Date", "Amount (GHS)", "Fee (GHS)", "Net (GHS)",
      "Currency", "Status", "Provider", "Payment Method", "Mode", "Payment ID"
    ].freeze

    PII_COLUMN_KEYS = ["Customer MSISDN", "Customer Email"].freeze

    def initialize(from: nil, to: nil, date_op: nil, date_last_n: nil, date_last_unit: nil,
                   status: nil, method: nil, provider: nil, currency: nil, risk: nil,
                   amount_min: nil, amount_max: nil, mode: nil, can_view_pii: false)
      @from           = from
      @to             = to
      @date_op        = date_op
      @date_last_n    = date_last_n
      @date_last_unit = date_last_unit
      @status         = status
      @method         = method
      @provider       = provider
      @currency       = currency
      @risk           = risk
      @amount_min     = amount_min
      @amount_max     = amount_max
      @mode           = mode
      @can_view_pii   = can_view_pii
    end

    def view_template
      render UI::ExportModal.new(
        title:            "Export payments",
        form_action:      payments_exports_path,
        columns:          ALL_COLUMNS,
        extra_columns:    @can_view_pii ? PII_COLUMN_KEYS : [],
        hidden_fields:    {
          mode: @mode, status: @status, method: @method, provider: @provider,
          currency: @currency, risk: @risk, amount_min: @amount_min,
          amount_max: @amount_max, from: @from, to: @to
        },
        from:             @from,
        to:               @to,
        has_active_filter: [@from, @to, @date_op, @date_last_n, @status, @method,
                            @provider, @currency, @risk, @amount_min, @amount_max].any?(&:present?)
      )
    end
  end
end
