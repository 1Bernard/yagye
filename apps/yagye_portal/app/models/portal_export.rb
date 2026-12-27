# frozen_string_literal: true

class PortalExport < ApplicationRecord
  FORMATS  = %w[csv xlsx].freeze
  STATUSES = %w[pending ready failed].freeze
  TTL      = 24.hours

  belongs_to :user
  has_one_attached :file, dependent: :purge_later

  scope :for_user,     ->(u) { where(user: u) }
  scope :recent,              -> { order(created_at: :desc) }
  scope :not_expired,         -> { where("expires_at IS NULL OR expires_at > ?", Time.current) }

  def ready?   = status == "ready"
  def pending? = status == "pending"
  def failed?  = status == "failed"

  def filename
    "#{namespace}_export_#{created_at.strftime('%Y%m%d_%H%M%S')}.#{format}"
  end

  def mark_ready!(attached_file, row_count:)
    update!(status: "ready", row_count: row_count, expires_at: TTL.from_now)
    file.attach(attached_file)
  end

  def mark_failed!(message)
    update!(status: "failed", error_message: message)
  end
end
