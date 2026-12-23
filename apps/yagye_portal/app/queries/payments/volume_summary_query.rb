# frozen_string_literal: true

module Payments
  # Computes all metrics needed by the dashboard in a single sweep.
  # Receives a policy-scoped relation so merchant vs. ops isolation is
  # enforced before any aggregation runs.
  class VolumeSummaryQuery
    PROVIDER_COLORS = {
      "mtn_momo"           => "#FFCC00",
      "mtn_momo_gh"        => "#FFCC00",
      "mtn"                => "#FFCC00",
      "telecel_cash"       => "#E2001A",
      "telecel_cash_gh"    => "#E2001A",
      "vodafone"           => "#E2001A",
      "vodafone_cash"      => "#E2001A",
      "airteltigo"         => "#FF6B00",
      "airteltigo_money_gh" => "#FF6B00",
      "airtel_tigo"        => "#FF6B00",
      "simulator"          => "#6b7280",
      "paystack"           => "#00C3F7",
      "paystack_gh"        => "#00C3F7",
      "flutterwave"        => "#F5A623",
      "flutterwave_gh"     => "#F5A623",
      "stripe"             => "#635BFF"
    }.freeze

    METHOD_COLORS = {
      "mobile_money"  => "#F97316",   # orange  — warm, mobile-feel, distinct from status colors
      "card"          => "#6366F1",   # indigo  — distinct from brand blue (#3D47F5)
      "bank_transfer" => "#0EA5E9"    # sky     — distinct from success green (#16a34a)
    }.freeze

    def initialize(relation = Payment.all, from: nil, to: nil, currency: nil)
      @relation = relation
      @to       = to   || Time.current
      @from     = from || @to.beginning_of_month
      @currency = currency.presence
    end

    def call
      @relation = @relation.where(mode: Current.mode) if Current.mode.present?

      # vol_scope filters by currency for all amount aggregations.
      # @relation (unscoped) is used for counts so they remain currency-neutral —
      # a pending or failed payment in USD still counts toward the merchant's totals.
      vol_scope = @currency.present? ? @relation.where(currency: @currency) : @relation

      duration     = @to - @from
      prev_start   = @from - duration
      window_start = @from.to_date
      window_days  = (@to.to_date - window_start).to_i + 1

      # Currency-neutral scopes (for counts only)
      cleared_statuses = %w[paid partially_refunded refunded escrow_released]
      ever_paid_all    = @relation.where(status: cleared_statuses)
      window_paid_all  = ever_paid_all.where(paid_at: @from..@to)
      window_all       = @relation.where(created_at: @from..@to)
      prev_all         = @relation.where(created_at: prev_start...@from)

      # Currency-scoped scopes (for all amount sums and breakdowns)
      ever_paid_vol    = vol_scope.where(status: cleared_statuses)
      window_paid_vol  = ever_paid_vol.where(paid_at: @from..@to)
      prev_paid_vol    = ever_paid_vol.where(paid_at: prev_start...@from)
      window_refunded  = vol_scope.where(status: "refunded", updated_at: @from..@to)

      daily_sums = ever_paid_vol
                     .where(paid_at: @from.beginning_of_day..@to)
                     .group("DATE(paid_at)")
                     .order("DATE(paid_at)")
                     .sum(:amount)

      provider_totals      = window_paid_vol.group(:provider).sum(:amount)
      method_totals        = window_paid_vol.group(:payment_method).sum(:amount)
      momo_provider_totals = window_paid_vol.where(payment_method: "mobile_money").group(:provider).sum(:amount)
      total_vol            = provider_totals.values.sum.to_f
      momo_vol             = momo_provider_totals.values.sum.to_f

      # Counts are currency-neutral; volumes are currency-scoped.
      success_count   = window_paid_all.count
      tx_count        = window_all.count
      gross_volume    = window_paid_vol.sum(:amount)
      refunded_volume = window_refunded.sum(:amount)
      refunded_count  = window_refunded.count

      {
        volume:          gross_volume,
        net_volume:      gross_volume - refunded_volume,
        refunded_volume: refunded_volume,
        refunded_count:  refunded_count,
        prev_volume:     prev_paid_vol.sum(:amount),
        tx_count:        tx_count,
        prev_tx_count:   prev_all.count,
        success_count:   success_count,
        pending_count:   @relation.where(status: %w[created initiated processing requires_action escrow_held escrow_disputed]).count,
        escrow_held_count:  @relation.where(status: %w[escrow_held escrow_disputed]).count,
        escrow_held_amount: vol_scope.where(status: %w[escrow_held escrow_disputed]).sum(:amount),
        failed_count:    window_all.where(status: "failed").count,
        success_rate:    tx_count.positive? ? (success_count.to_f / tx_count * 100).round(1) : nil,
        chart_dates:     build_date_labels(window_start, window_days),
        chart_values:    build_chart_values(daily_sums, window_start, window_days),
        provider_data:      build_provider_data(provider_totals, total_vol),
        momo_provider_data: build_provider_data(momo_provider_totals, momo_vol),
        method_data:        build_method_data(method_totals, total_vol)
      }
    end

    private

    def build_date_labels(from, days)
      (0...days).map { |i| (from + i).strftime("%-d %b") }
    end

    def build_chart_values(daily_sums, from, days)
      (0...days).map { |i| (daily_sums[from + i] || 0) / 100.0 }
    end

    def build_method_data(method_totals, total_vol)
      all_methods = [
        [ "mobile_money",  "Mobile Money" ],
        [ "card",          "Card" ],
        [ "bank_transfer", "Bank Transfer" ]
      ]

      # Include all 3 standard rails so the card never looks empty when only 1 method has volume,
      # plus any additional custom payment_method keys present in DB.
      seen_keys = all_methods.map(&:first)
      extra_keys = method_totals.keys.compact.map(&:to_s) - seen_keys
      ordered = all_methods + extra_keys.map { |k| [ k, k.humanize ] }

      ordered.map do |key, label|
        amt = method_totals[key].to_i + method_totals[key.to_sym].to_i
        # Avoid double counting if keys are already strings
        amt = method_totals[key].to_i if method_totals.key?(key)
        pct = total_vol.positive? ? (amt / total_vol * 100).round(1) : 0.0
        {
          key:    key,
          name:   label,
          amount: amt,
          pct:    pct,
          color:  METHOD_COLORS.fetch(key, "#9ca3af")
        }
      end.sort_by { |m| [ -m[:amount], m[:name] ] }
    end

    def build_provider_data(provider_totals, total_vol)
      provider_totals.filter_map do |key, amt|
        next if key.blank?
        pct = total_vol.positive? ? (amt / total_vol * 100).round(1) : 0.0
        {
          key:    key.to_s,
          name:   Payment::PROVIDERS.fetch(key.to_s, key.to_s.humanize),
          amount: amt,
          pct:    pct,
          color:  PROVIDER_COLORS.fetch(key.to_s, "#9ca3af")
        }
      end.sort_by { |p| -p[:amount] }
    end
  end
end
