class PortalMerchantApplication < ApplicationRecord
  self.primary_key = "application_code"

  STATUSES = %w[submitted under_review approved rejected suspended].freeze

  scope :pending_review, -> { where(portal_merchant_applications: { status: %w[submitted under_review] }) }
  scope :by_status, ->(s) { where(portal_merchant_applications: { status: s }) }
  scope :recent, -> { order("portal_merchant_applications.last_applied_at DESC") }

  def approved?
    status == "approved"
  end

  def rejected?
    status == "rejected"
  end

  def suspended?
    status == "suspended"
  end

  def pending?
    status.in?(%w[submitted under_review])
  end

  def live?
    status == "approved"
  end

  def status_label
    status.humanize
  end
end
