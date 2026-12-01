# frozen_string_literal: true

class LeadEventsConsumer < ApplicationConsumer
  def consume
    messages.each do |message|
      event = Acl::CoreLeadEvent.new(message.payload)
      next unless event.valid?

      case event.event_type
      when "lead.created"
        upsert_lead(event)
      end
    end
  end

  private

  def upsert_lead(event)
    lead = PortalSalesLead.find_or_initialize_by(lead_code: event.lead_code)
    lead.assign_attributes(
      status:          lead.status.presence || "new",
      email:           event.email,
      first_name:      event.first_name,
      last_name:       event.last_name,
      phone:           event.phone,
      country:         event.country,
      revenue_band:    event.revenue_band,
      job_level:       event.job_level,
      job_function:    event.job_function,
      use_case:        event.use_case,
      website_url:     event.website_url,
      notes:           event.notes,
      marketing_opt_in: event.marketing_opt_in,
      source:          event.source,
      last_event_id:   event.event_id,
      last_applied_at: Time.current
    )
    lead.save!
  rescue ActiveRecord::RecordNotUnique
    # Idempotent: lead already exists, skip
  end
end
