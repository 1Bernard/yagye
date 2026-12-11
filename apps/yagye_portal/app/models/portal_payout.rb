# frozen_string_literal: true

class PortalPayout < ApplicationRecord
  include MoneyDisplayable
  self.table_name  = "portal_payouts"
  self.primary_key = "payout_code"

  STATES = %w[scheduled validating reserving submitted paid returned failed cancelled].freeze

  scope :for_merchant,  ->(code) { where(merchant_code: code) }
  scope :in_flight,     -> { where(state: %w[scheduled validating reserving submitted]) }
  scope :disbursements, -> { where(is_disbursement: true) }
  scope :settlements,   -> { where(is_disbursement: false) }

  def formatted_amount = format_minor_units(amount, currency)
  def disbursement?    = is_disbursement?
  def created_at       = last_applied_at
end
