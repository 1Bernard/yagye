# frozen_string_literal: true

module Payments
  module CustomersHelper
    HIGH_VALUE_THRESHOLD_CENTS = 100_000   # GHS 1,000
    NEW_WINDOW_DAYS            = 30
    CHURN_WINDOW_DAYS          = 90

    # BoG MoMo velocity limits (minor units = pesewas)
    VELOCITY_LIMITS = {
      "tier_1" => { daily: 100_000,   monthly: 500_000   },  # GHS 1k / GHS 5k
      "tier_2" => { daily: 500_000,   monthly: 3_000_000  },  # GHS 5k / GHS 30k
      "tier_3" => { daily: 2_000_000, monthly: 20_000_000 }   # GHS 20k / GHS 200k
    }.freeze

    # Returns array of symbols: :new, :high_value, :churned
    def customer_segments(stat)
      return [] unless stat
      # high_value based on GHS lifetime volume (MoMo threshold); card USD payments excluded.
      ghs_total = (stat[:volumes] || {})["GHS"].to_i
      segs = []
      segs << :new        if stat[:first_payment_at] && stat[:first_payment_at] >= NEW_WINDOW_DAYS.days.ago
      segs << :high_value if ghs_total >= HIGH_VALUE_THRESHOLD_CENTS
      segs << :churned    if stat[:last_payment_at] && stat[:last_payment_at] < CHURN_WINDOW_DAYS.days.ago
      segs
    end

    # Returns :ok, :near_limit, :at_limit, or :unknown
    # BoG velocity limits apply to GHS mobile money only.
    # Card and bank_transfer have different limit structures and are not shown here.
    def velocity_status(stat, kyc_tier, payment_method: "mobile_money")
      return :unknown unless payment_method == "mobile_money"
      return :unknown unless stat
      limits = VELOCITY_LIMITS[kyc_tier.to_s]
      return :unknown unless limits

      ghs_today = (stat[:today_volumes] || {})["GHS"].to_f
      ghs_mtd   = (stat[:mtd_volumes]   || {})["GHS"].to_f

      case [ ghs_today / limits[:daily], ghs_mtd / limits[:monthly] ].max
      when (1.0..)  then :at_limit
      when (0.8..)  then :near_limit
      else               :ok
      end
    end

    def velocity_limits_for(kyc_tier)
      VELOCITY_LIMITS[kyc_tier.to_s]
    end
  end
end
