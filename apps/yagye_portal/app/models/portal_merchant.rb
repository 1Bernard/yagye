# frozen_string_literal: true

# Read model populated by Karafka consumers on merchant.* events from Core.
# Never written to directly from controllers or services — only consumers touch this.
class PortalMerchant < ApplicationRecord
  self.primary_key = "merchant_code"

  validates :merchant_code, presence: true

  def self.find_for(merchant_code)
    find_by(merchant_code: merchant_code)
  end

  def self.display_name_for(merchant_code)
    return nil if merchant_code.blank?

    rec  = find_by(merchant_code: merchant_code)
    name = rec&.trading_name.presence || rec&.legal_name.presence
    return name if name.present?

    app  = PortalMerchantApplication.where(merchant_code: merchant_code).order(last_applied_at: :desc).first
    name = app&.trading_name.presence || app&.legal_name.presence

    name ||= MerchantMembership.where(merchant_code: merchant_code).order(created_at: :desc).pick(:merchant_name).presence
    name ||= PortalMerchantBranding.find_by(merchant_code: merchant_code)&.display_name.presence

    if name.blank?
      res = CoreApiClient.new.get_kyb_status(merchant_code)
      if res.success? && (m = res.body["merchant"]).is_a?(Hash)
        name = m["trading_name"].presence || m["legal_name"].presence
        backfill_name!(merchant_code, name, country: m["country"]) if name.present?
      end
    else
      backfill_name!(merchant_code, name, country: app&.country)
    end

    name
  rescue StandardError
    nil
  end

  def self.backfill_name!(merchant_code, name, country: nil)
    return if merchant_code.blank? || name.blank?

    find_or_initialize_by(merchant_code: merchant_code).tap do |m|
      m.trading_name    = m.trading_name.presence || name
      m.legal_name      = m.legal_name.presence   || name
      m.country         = m.country.presence      || country.presence || "GH"
      m.last_applied_at ||= Time.current
    end.save!
  rescue StandardError
    nil
  end

  def self.short_code(code)
    s = code.to_s
    s.match?(/\A(mch_)?[0-9a-f]{8}-[0-9a-f]{4}-/i) ? "#{s.first(16)}…" : s
  end
end
