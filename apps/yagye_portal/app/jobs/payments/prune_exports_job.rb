# frozen_string_literal: true

module Payments
  # Cleans up portal_exports rows and their S3 objects in two passes:
  #   1. Ready exports past their expires_at (file already served, TTL elapsed).
  #   2. Stuck pending/failed exports older than 48 h (job died or never ran).
  # has_one_attached dependent: :purge_later means destroy kicks off an async
  # ActiveStorage::PurgeJob per record — the S3 object is removed without blocking.
  class PruneExportsJob < ApplicationJob
    queue_as :background

    STUCK_AFTER = 48.hours

    def perform
      expired_count = purge_expired_ready
      stuck_count   = purge_stuck

      Rails.logger.info(
        "[Payments::PruneExportsJob] Pruned #{expired_count} expired + #{stuck_count} stuck portal_exports"
      )
    end

    private

    def purge_expired_ready
      count = 0
      PortalExport
        .where(status: "ready")
        .where("expires_at < ?", Time.current)
        .find_each(batch_size: 100) { |e| e.destroy; count += 1 }
      count
    rescue => e
      Rails.logger.error("[Payments::PruneExportsJob] expired purge failed: #{e.message}")
      0
    end

    def purge_stuck
      count = 0
      PortalExport
        .where(status: %w[pending failed])
        .where("created_at < ?", STUCK_AFTER.ago)
        .find_each(batch_size: 100) { |e| e.destroy; count += 1 }
      count
    rescue => e
      Rails.logger.error("[Payments::PruneExportsJob] stuck purge failed: #{e.message}")
      0
    end
  end
end
