# frozen_string_literal: true

class PortalSettlement < ApplicationRecord
  include MoneyDisplayable
  self.table_name  = "portal_settlements"
  self.primary_key = "settlement_code"

  STATES = %w[pending processing settled awaiting_approval dispatch_rejected dispatched reconciling reconciled disputed failed].freeze

  scope :for_merchant,     ->(code) { where(merchant_code: code) }
  scope :for_portal_mode,  ->(m)    { m == "live" ? where(mode: "live") : where(mode: Payment::TEST_MODES) }

  def formatted_expected_net  = format_minor_units(expected_net, currency)
  def formatted_reported_net  = reported_net ? format_minor_units(reported_net, currency) : "—"
  def formatted_gross_amount  = gross_amount ? format_minor_units(gross_amount, currency) : "—"
  def formatted_platform_fees = platform_fees ? format_minor_units(platform_fees, currency) : "—"
  def period_label            = "#{period_start.strftime("%d %b")} – #{period_end.strftime("%d %b %Y")}"
  def provider_name           = Payment::PROVIDERS.fetch(provider_code.to_s, provider_code.to_s.humanize)
  def created_at             = last_applied_at
  def dispatched?            = bank_dispatch_ref.present?
  def awaiting_approval?     = state == "awaiting_approval"
  def dispatch_rejected?     = state == "dispatch_rejected"
end
