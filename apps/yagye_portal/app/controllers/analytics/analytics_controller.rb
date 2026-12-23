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
      merchant   = !current_user.internal_staff?
      all_rows   = Payments::FeeStatementQuery.new(payment_scope).call(from: from, to: to, currency: currency, group_by_method: merchant)
      all_rows   = filter_rows_by_query(all_rows, query, group_by_method: merchant) if query.present?
      psp_rows   = all_rows.select { |r| r.fee_kind == "psp_margin" }
      orch_rows  = all_rows.select { |r| r.fee_kind == "orchestration_fee" }
      rows       = psp_rows
      total_fees = psp_rows.sum(&:total_fees)

      # Total paid tx count across all currencies — the currency tab filters money
      # amounts only; the transaction count is currency-agnostic.
      total_tx_count = payment_scope
        .where(status: %w[paid escrow_released])
        .where("paid_at >= ? AND paid_at <= ?", from, to)
        .where("fee_amount IS NOT NULL AND fee_amount > 0")
        .count

      disbursement_total = disbursement_fee_total(from, to, currency)

      momo_breakdown = if merchant
        Payments::FeeStatementQuery.new(
          payment_scope.where(payment_method: "mobile_money", fee_kind: "psp_margin").where.not(provider: "simulator")
        ).call(from: from, to: to, currency: currency, group_by_method: false)
                         .select { |r| r.fee_kind == "psp_margin" }
      end

      card_breakdown = if merchant
        Payments::FeeStatementQuery.new(
          payment_scope.where(payment_method: "card", fee_kind: "psp_margin")
        ).call(from: from, to: to, currency: currency, group_by_method: false)
                         .select { |r| r.fee_kind == "psp_margin" }
      end

      render Analytics::FeeStatementView.new(
        rows:                rows,
        total_fees:          total_fees,
        total_tx_count:      total_tx_count,
        orch_rows:           orch_rows,
        orch_total_fees:     orch_rows.sum(&:total_fees),
        disbursement_total:  disbursement_total,
        from:                from,
        to:                  to,
        currency:            currency,
        query:               query,
        has_custom_range:    params[:from].present? || params[:to].present?,
        internal_staff:      current_user.internal_staff?,
        momo_breakdown:      momo_breakdown,
        card_breakdown:      card_breakdown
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
      merchant = !current_user.internal_staff?
      rows     = Payments::ProviderPerformanceQuery.new(payment_scope).call(from: from, to: to, currency: currency, group_by_method: merchant)
      rows     = filter_rows_by_query(rows, query, group_by_method: merchant) if query.present?

      momo_breakdown = if merchant
        Payments::ProviderPerformanceQuery.new(
          payment_scope.where(payment_method: "mobile_money")
        ).call(from: from, to: to, currency: currency, group_by_method: false)
      end

      card_breakdown = if merchant
        Payments::ProviderPerformanceQuery.new(
          payment_scope.where(payment_method: "card")
        ).call(from: from, to: to, currency: currency, group_by_method: false)
      end

      render Analytics::ProviderPerformanceView.new(
        rows:             rows,
        from:             from,
        to:               to,
        currency:         currency,
        query:            query,
        has_custom_range: params[:from].present? || params[:to].present?,
        internal_staff:   current_user.internal_staff?,
        momo_breakdown:   momo_breakdown,
        card_breakdown:   card_breakdown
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

    def disbursement_fee_total(from, to, currency)
      scope = PortalPayout.disbursements.where(currency: currency)
      scope = if current_user.internal_staff?
        scope.where(mode: "live")
      else
        scope.for_merchant(current_user.merchant_code)
             .where(mode: Current.mode || "live")
      end
      scope = scope.where(last_applied_at: from..to).where(state: "paid")
      scope.sum(:fee_amount)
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

    METHOD_TYPE_LABELS = {
      "mobile_money"  => "Mobile Money",
      "card"          => "Card",
      "bank_transfer" => "Bank Transfer"
    }.freeze

    def filter_rows_by_query(rows, query, group_by_method: false)
      q = query.downcase
      rows.select do |r|
        key   = r.provider.to_s
        label = if group_by_method
          METHOD_TYPE_LABELS.fetch(key, key.humanize)
        else
          Payment::PROVIDERS.fetch(key, key.humanize)
        end
        key.downcase.include?(q) || label.downcase.include?(q)
      end
    end
  end
end
