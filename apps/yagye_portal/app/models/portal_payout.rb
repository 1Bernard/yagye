# frozen_string_literal: true

class PortalPayout < ApplicationRecord
  include MoneyDisplayable
  self.table_name  = "portal_payouts"
  self.primary_key = "payout_code"

  STATES = %w[scheduled validating reserving submitted paid returned failed cancelled awaiting_funds].freeze

  scope :for_merchant,     ->(code) { where(merchant_code: code) }
  scope :in_flight,        -> { where(state: %w[scheduled validating reserving submitted awaiting_funds]) }
  scope :awaiting_funds,   -> { where(state: "awaiting_funds") }
  scope :disbursements, -> { where(is_disbursement: true) }
  scope :settlements,   -> { where(is_disbursement: false) }

  def formatted_amount     = format_minor_units(amount, currency)
  def formatted_fee_amount = format_minor_units(fee_amount, currency)
  def disbursement?        = is_disbursement?
  def created_at           = last_applied_at
end
