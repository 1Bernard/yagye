class Payment < ApplicationRecord
  include MoneyDisplayable

  self.table_name = "portal_payments"

  STATUSES   = %w[created processing requires_action paid failed cancelled indeterminate refunded disputed].freeze
  TEST_MODES = %w[simulation sandbox test].freeze

  PROVIDERS = {
    "mtn_momo"           => "MTN MoMo",
    "mtn_momo_gh"        => "MTN MoMo",
    "mtn"                => "MTN MoMo",
    "telecel_cash"       => "Telecel Cash",
    "telecel_cash_gh"    => "Telecel Cash",
    "vodafone"           => "Telecel Cash",
    "vodafone_cash"      => "Telecel Cash",
    "airteltigo"         => "AirtelTigo Money",
    "airteltigo_money_gh" => "AirtelTigo Money",
    "airtel_tigo"        => "AirtelTigo Money",
    "simulator"          => "Gateway Simulator",
    "stripe"             => "Stripe",
    "paystack"           => "Paystack",
    "flutterwave"        => "Flutterwave"
  }.freeze

  # Providers that sit outside Yagye's native rail. These need an explicit
  # "via <PSP>" label on transaction rows so merchants can distinguish a
  # Paystack MoMo from a Yagye-native MTN MoMo payment.
  EXTERNAL_PSPS = %w[stripe paystack flutterwave].freeze

  PROVIDER_LOGOS = {
    "mtn_momo"           => "momo.png",
    "mtn_momo_gh"        => "momo.png",
    "mtn"                => "momo.png",
    "telecel_cash"       => "telecel.png",
    "telecel_cash_gh"    => "telecel.png",
    "vodafone"           => "telecel.png",
    "vodafone_cash"      => "telecel.png",
    "airteltigo"         => "at.png",
    "airteltigo_money_gh" => "at.png",
    "airtel_tigo"        => "at.png"
  }.freeze

  CARD_BRAND_LOGOS = {
    "visa"       => "visa.png",
    "mastercard" => "mastercard.png"
  }.freeze

  METHOD_LOGOS = {}.freeze

  scope :for_merchant,    ->(code) { where(portal_payments: { merchant_code: code }) }
  scope :by_status,       ->(s)    { where(portal_payments: { status: s }) }
  scope :search_ref,      ->(q)    { where("portal_payments.reference ILIKE ? OR portal_payments.customer_msisdn LIKE ? OR portal_payments.customer_email ILIKE ?", "%#{sanitize_sql_like(q)}%", "%#{sanitize_sql_like(q)}%", "%#{sanitize_sql_like(q)}%") }
  scope :recent,                   -> { order("portal_payments.created_at DESC") }
  scope :for_portal_mode, ->(m)    { m == "live" ? where(portal_payments: { mode: "live" }) : where(portal_payments: { mode: TEST_MODES }) }

  # Maps the DB mode ("simulation"/"sandbox"/"live") to the two-state portal toggle ("test"/"live").
  def portal_mode = TEST_MODES.include?(mode) ? "test" : "live"

  def masked_msisdn
    return nil unless customer_msisdn.present?

    customer_msisdn.gsub(/(\d{3})\d{3}(\d+)/, '\1 *** \2')
  end

  def customer_display
    customer_email.presence || masked_msisdn || "—"
  end

  def formatted_amount       = format_minor_units(amount, currency)
  def formatted_fee_amount   = fee_amount.present? ? format_minor_units(fee_amount, currency) : nil
  def formatted_net_amount   = net_amount.present? ? format_minor_units(net_amount, currency) : formatted_amount

  def has_fee? = fee_amount.present? && fee_amount.positive?

  def provider_label
    PROVIDERS.fetch(provider.to_s, provider.to_s.humanize)
  end

  def method_type_label
    case payment_method
    when "mobile_money"  then "Mobile Money"
    when "card"          then "Card"
    when "bank_transfer" then "Bank Transfer"
    else payment_method&.humanize || "—"
    end
  end

  def method_label
    case payment_method
    when "mobile_money"
      # External PSPs (Stripe, Paystack, Flutterwave) also offer MoMo in some markets.
      # Show "Mobile Money" for them — the PSP context comes from external_psp_label.
      # Native rail: show the network name (MTN MoMo, Telecel Cash, etc.).
      EXTERNAL_PSPS.include?(provider.to_s) ? "Mobile Money" : (provider_label.presence || "Mobile Money")
    when "card"          then "Card"
    when "bank_transfer" then "Bank Transfer"
    else payment_method&.humanize || "—"
    end
  end

  # Returns "via Stripe" / "via Paystack" etc. for payments routed through an
  # external PSP — nil for Yagye-native rail and the simulator.
  # Used to render a secondary label on transaction rows.
  def external_psp_label
    return nil unless EXTERNAL_PSPS.include?(provider.to_s)
    "via #{PROVIDERS.fetch(provider.to_s, provider.to_s.humanize)}"
  end

  def method_logo
    case payment_method
    when "mobile_money"
      PROVIDER_LOGOS[provider.to_s] || METHOD_LOGOS[payment_method.to_s]
    when "card"
      brand = metadata&.dig("card_brand").to_s.downcase
      CARD_BRAND_LOGOS[brand] || "visa.png"
    else
      METHOD_LOGOS[payment_method.to_s]
    end
  end

  def method_icon
    case payment_method
    when "mobile_money"  then :phone
    when "card"          then :credit_card
    when "bank_transfer" then :bank
    else :layers
    end
  end
end
