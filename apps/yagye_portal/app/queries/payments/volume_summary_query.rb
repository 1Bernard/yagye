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

    CHART_DAYS = 90

    def initialize(relation = Payment.all)
      @relation = relation
    end

    def call
      @relation = @relation.where(mode: Current.mode) if Current.mode.present?

      now        = Time.current
      mtd_start  = now.beginning_of_month
      prev_start = mtd_start.prev_month
      prev_end   = prev_start + now.day.days

      # "ever_paid" = payments that reached paid state, whether later refunded or not.
      # Gross volume is always computed over this set; net = gross − refunded.
      ever_paid     = @relation.where(status: %w[paid partially_refunded refunded])
      mtd_paid      = ever_paid.where(paid_at: mtd_start..now)
      mtd_all       = @relation.where(created_at: mtd_start..now)
      prev_paid     = ever_paid.where(paid_at: prev_start...prev_end)
      prev_all      = @relation.where(created_at: prev_start...prev_end)
      mtd_refunded  = @relation.where(status: "refunded", updated_at: mtd_start..now)

      window_start = CHART_DAYS.days.ago.to_date
      daily_sums   = ever_paid
                       .where("paid_at >= ?", window_start.beginning_of_day)
                       .group("DATE(paid_at)")
                       .order("DATE(paid_at)")
                       .sum(:amount)

      provider_totals = ever_paid.where(paid_at: mtd_start..now).group(:provider).sum(:amount)
      method_totals   = ever_paid.where(paid_at: mtd_start..now).group(:payment_method).sum(:amount)
      total_vol       = provider_totals.values.sum.to_f

      success_count    = mtd_paid.count
      tx_count         = mtd_all.count
      gross_volume     = mtd_paid.sum(:amount)
      refunded_volume  = mtd_refunded.sum(:amount)
      refunded_count   = mtd_refunded.count

      {
        volume:          gross_volume,
        net_volume:      gross_volume - refunded_volume,
        refunded_volume: refunded_volume,
        refunded_count:  refunded_count,
        prev_volume:     prev_paid.sum(:amount),
        tx_count:          tx_count,
        prev_tx_count:     prev_all.count,
        success_count:     success_count,
        pending_count:     @relation.where(status: %w[created initiated processing requires_action]).count,
        failed_count:      mtd_all.where(status: "failed").count,
        success_rate:      tx_count.positive? ? (success_count.to_f / tx_count * 100).round(1) : nil,
        chart_dates:       build_date_labels(window_start),
        chart_values:      build_chart_values(daily_sums, window_start),
        provider_data:     build_provider_data(provider_totals, total_vol),
        method_data:       build_method_data(method_totals, total_vol)
      }
    end

    private

    def build_date_labels(from)
      (0...CHART_DAYS).map { |i| (from + i).strftime("%-d %b") }
    end

    def build_chart_values(daily_sums, from)
      (0...CHART_DAYS).map { |i| (daily_sums[from + i] || 0) / 100.0 }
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
