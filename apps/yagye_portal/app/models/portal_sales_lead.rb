# frozen_string_literal: true

class PortalSalesLead < ApplicationRecord
  self.primary_key = "lead_code"

  STATUSES = %w[new contacted qualified converted disqualified].freeze

  scope :pending,   -> { where(status: %w[new contacted]) }
  scope :qualified, -> { where(status: %w[qualified]) }
  scope :by_status, ->(s) { where(status: s) }
  scope :recent,    -> { order(created_at: :desc) }
  scope :unassigned, -> { where(assigned_to: nil) }

  def full_name = "#{first_name} #{last_name}".strip
  def new?        = status == "new"
  def contacted?  = status == "contacted"
  def qualified?  = status == "qualified"
  def converted?  = status == "converted"
  def pending?    = status.in?(%w[new contacted])

  def status_label = status.humanize
end
