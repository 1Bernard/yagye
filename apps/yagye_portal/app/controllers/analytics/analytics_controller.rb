# frozen_string_literal: true

module Analytics
  class AnalyticsController < ApplicationController
    SUPPORTED_CURRENCIES = %w[GHS USD EUR GBP].freeze
    DEFAULT_DAYS = 30

    def fee_statement
      authorize :analytics, :view?
      from, to   = resolve_date_range
      currency   = resolve_currency
      query      = params[:q].to_s.strip
      rows       = Payments::FeeStatementQuery.new(payment_scope).call(from: from, to: to, currency: currency)
      rows       = filter_rows_by_query(rows, query) if query.present?
      total_fees = rows.sum(&:total_fees)

      render Analytics::FeeStatementView.new(
        rows:             rows,
        total_fees:       total_fees,
        from:             from,
        to:               to,
        currency:         currency,
        query:            query,
        has_custom_range: params[:from].present? || params[:to].present?
      )
    end

    def filter_fee_statement
      authorize :analytics, :view?
      render Analytics::FilterView.new(
        action_url: analytics_fee_statement_path,
        category:   "Fee Statement",
        from:       params[:from],
        to:         params[:to],
        currency:   resolve_currency,
        query:      params[:q]
      )
    end

    def provider_performance
      authorize :analytics, :view?
      from, to = resolve_date_range
      currency = resolve_currency
      query    = params[:q].to_s.strip
      rows     = Payments::ProviderPerformanceQuery.new(payment_scope).call(from: from, to: to, currency: currency)
      rows     = filter_rows_by_query(rows, query) if query.present?

      render Analytics::ProviderPerformanceView.new(
        rows:             rows,
        from:             from,
        to:               to,
        currency:         currency,
        query:            query,
        has_custom_range: params[:from].present? || params[:to].present?
      )
    end

    def filter_provider_performance
      authorize :analytics, :view?
      render Analytics::FilterView.new(
        action_url: analytics_provider_performance_path,
        category:   "Channel Performance",
        from:       params[:from],
        to:         params[:to],
        currency:   resolve_currency,
        query:      params[:q]
      )
    end

    private

    def payment_scope
      if current_user.internal_staff?
        Payment.where(mode: "live")
      else
        Payment.for_merchant(current_user.merchant_code)
               .for_portal_mode(Current.mode || "live")
      end
    end

    def resolve_date_range
      from = parse_date(params[:from]) || DEFAULT_DAYS.days.ago.beginning_of_day
      to   = parse_date(params[:to])   || Time.current.end_of_day
      [ from, to ]
    end

    def resolve_currency
      c = params[:currency].to_s.upcase
      SUPPORTED_CURRENCIES.include?(c) ? c : "GHS"
    end

    def parse_date(val)
      return nil if val.blank?
      Time.zone.parse(val.to_s)
    rescue ArgumentError
      nil
    end

    def filter_rows_by_query(rows, query)
      q = query.downcase
      rows.select do |r|
        code  = r.provider.to_s.downcase
        label = Payment::PROVIDERS.fetch(r.provider.to_s, r.provider.to_s.humanize).downcase
        code.include?(q) || label.include?(q)
      end
    end
  end
end
