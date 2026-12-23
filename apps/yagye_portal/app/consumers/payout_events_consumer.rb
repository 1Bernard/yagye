# frozen_string_literal: true

class PayoutEventsConsumer < ApplicationConsumer
  def consume
    messages.each do |message|
      upsert(message.payload)
    rescue StandardError => e
      Rails.logger.error("PayoutEventsConsumer: #{e.message}")
    end
  end

  private

  STATE_PRECEDENCE = {
    "scheduled"      => 1,
    "validating"     => 2,
    "awaiting_funds" => 2,
    "reserving"      => 3,
    "submitted"      => 4,
    "dispatched"     => 4,
    "paid"           => 5,
    "completed"      => 5,
    "failed"         => 5,
    "returned"       => 5,
    "cancelled"      => 5
  }.freeze

  def upsert(payload)
    evt = Acl::CorePayoutEvent.new(payload)
    return unless evt.valid?

    existing = PortalPayout.find_by(payout_code: evt.payout_code)
    return if existing&.last_event_id == evt.event_id && evt.event_id.present?

    if existing && evt.state.present?
      old_rank = STATE_PRECEDENCE.fetch(existing.state, 0)
      new_rank = STATE_PRECEDENCE.fetch(evt.state, 0)
      return if new_rank < old_rank
    end

    attrs = {
      payout_code:             evt.payout_code,
      merchant_code:           evt.merchant_code,
      mode:                    evt.mode,
      aggregate_version:       evt.aggregate_version,
      state:                   evt.state,
      amount:                  evt.amount,
      currency:                evt.currency,
      destination_type:        evt.destination_type,
      destination_fingerprint: evt.destination_fingerprint,
      recipient_name:          evt.recipient_name,
      is_disbursement:         evt.is_disbursement,
      scheduled_for:           evt.scheduled_for,
      failure_code:            evt.failure_code,
      fee_amount:              evt.fee_amount,
      last_event_id:           evt.event_id,
      last_applied_at:         Time.current
    }.compact

    # Transition events (validating, reserving, submitted, etc.) omit scheduled_for
    # because it doesn't change. PortalPayout.upsert generates an INSERT ... ON CONFLICT
    # DO UPDATE, and PostgreSQL validates NOT NULL on the INSERT attempt before the
    # conflict clause fires — causing a PG::NotNullViolation for missing columns.
    # For existing records, update_columns avoids the INSERT entirely.
    if existing
      existing.update_columns(attrs.except(:payout_code))
    else
      PortalPayout.upsert(attrs, unique_by: :payout_code, update_only: attrs.keys - [ :payout_code ])
    end
  end
end
