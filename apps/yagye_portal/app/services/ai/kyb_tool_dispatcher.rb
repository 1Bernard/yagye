# frozen_string_literal: true

module Ai
  # Dispatches KYB onboarding tools the LLM can call during conversational intake.
  # merchant_code is set at construction and never read from LLM input.
  #
  # PII contract: settlement MSISDNs and bank account numbers are NEVER collected
  # here. The save_settlement tool is intentionally absent — the AI prompt directs
  # the merchant to the settlement step form for that field.
  class KybToolDispatcher
    def initialize(merchant_code:, kyb_progress: nil)
      @merchant_code = merchant_code
      @kyb_progress  = kyb_progress
    end

    def dispatch(tool_name, input)
      case tool_name
      when "get_kyb_status"          then get_kyb_status
      when "save_business_profile"   then save_business_profile(input)
      when "save_contact_details"    then save_contact_details(input)
      when "save_registered_address" then save_registered_address(input)
      else { error: "unknown tool: #{tool_name}" }
      end
    end

    def tool_definitions
      [
        {
          name: "get_kyb_status",
          description: "Returns the merchant's current KYB verification status, step progress, and all already-saved field values. Call this first to know what is already filled in.",
          input_schema: { type: "object", properties: {} }
        },
        {
          name: "save_business_profile",
          description: "Saves the merchant's business profile information. Call this whenever the merchant shares any profile field. Omit fields the merchant has not provided.",
          input_schema: {
            type: "object",
            properties: {
              business_type: {
                type: "string",
                enum: %w[sole_proprietorship partnership llc private_limited public_limited ngo],
                description: "Legal structure — must be one of: sole_proprietorship, partnership, llc (Limited Liability Company), private_limited, public_limited, ngo"
              },
              registration_type: {
                type: "string",
                enum: %w[rgd gra other],
                description: "Registration authority — must be one of: rgd (Registrar General's Department), gra (Ghana Revenue Authority), other"
              },
              category: {
                type: "string",
                enum: %w[ecommerce_retail food_beverage professional_services education healthcare travel_hospitality entertainment_media nonprofit other],
                description: "Industry — must be one of: ecommerce_retail, food_beverage, professional_services, education, healthcare, travel_hospitality, entertainment_media, nonprofit, other"
              },
              employee_range: {
                type: "string",
                enum: %w[1_10 11_50 51_200 201_500 500_plus],
                description: "Company size (number of employees) — must be one of: 1_10 (1–10), 11_50 (11–50), 51_200 (51–200), 201_500 (201–500), 500_plus (500+)"
              },
              tin:                 { type: "string", description: "Tax ID (TIN) — Ghana Revenue Authority Tax Identification Number" },
              registration_number: { type: "string", description: "Registration number — RC number from RGD or reference number from GRA" }
            }
          }
        },
        {
          name: "save_contact_details",
          description: "Saves the merchant's business contact information. Call this whenever the merchant shares any contact field — email, phone, website, or social handle. Omit fields not yet provided.",
          input_schema: {
            type: "object",
            properties: {
              general_email:     { type: "string", description: "Main business email address for correspondence and account notices" },
              support_email:     { type: "string", description: "Customer support email address" },
              disputes_email:    { type: "string", description: "Email for chargebacks and payment disputes" },
              phone_number:      { type: "string", description: "Business phone number with country code, e.g. +233 24 000 0000 (NOT an MSISDN for mobile money payments)" },
              whatsapp_number:   { type: "string", description: "WhatsApp contact number" },
              website_url:       { type: "string", description: "Business website URL" },
              twitter_handle:    { type: "string", description: "X (Twitter) handle, e.g. @handle" },
              facebook_username: { type: "string", description: "Facebook page username" },
              instagram_handle:  { type: "string", description: "Instagram handle, e.g. @handle" }
            }
          }
        },
        {
          name: "save_registered_address",
          description: "Saves the merchant's registered business address — the legal address on the company registration certificate (RGD / GRA). Call this whenever the merchant shares their address details.",
          input_schema: {
            type: "object",
            properties: {
              country:        { type: "string", description: "Two-letter country code, e.g. GH for Ghana, NG for Nigeria" },
              region:         { type: "string", description: "Region or state, e.g. Greater Accra" },
              city:           { type: "string", description: "City or town" },
              street_address: { type: "string", description: "Street name and number" },
              gps_address:    { type: "string", description: "Ghana Post GPS address in format GH-XXX-XXXX, e.g. GH-123-4567" }
            }
          }
        }
      ]
    end

    private

    def get_kyb_status
      return { error: "KYB status unavailable" } unless @kyb_progress

      steps = @kyb_progress.steps.map do |s|
        { step: s.label, complete: s.complete, description: s.description }
      end

      docs = @kyb_progress.documents.map do |d|
        { kind: d["kind"], filename: d["filename"], status: d["status"] }
      end

      m    = @kyb_progress.merchant
      c    = @kyb_progress.contact || {}
      addr = @kyb_progress.registered_address || {}

      {
        overall_status:   if @kyb_progress.rejected? then "rejected"
                          elsif @kyb_progress.all_complete? then "submitted_for_review"
                          else "in_progress"
                          end,
        completed_steps:  @kyb_progress.completed_count,
        total_steps:      @kyb_progress.total_count,
        next_step:        @kyb_progress.current_step&.label,
        rejection_reason: @kyb_progress.rejection_reason,
        steps:            steps,
        uploaded_documents: docs,
        profile_fields: {
          business_type:       m["business_type"],
          registration_type:   m["registration_type"],
          category:            m["category"],
          employee_range:      m["employee_range"],
          tin:                 m["tin"],
          registration_number: m["registration_number"]
        },
        contact_fields: {
          general_email:     c["general_email"],
          support_email:     c["support_email"],
          disputes_email:    c["disputes_email"],
          phone_number:      c["phone_number"],
          whatsapp_number:   c["whatsapp_number"],
          website_url:       c["website_url"],
          twitter_handle:    c["twitter_handle"],
          facebook_username: c["facebook_username"],
          instagram_handle:  c["instagram_handle"]
        },
        registered_address: {
          country:        addr["country"],
          region:         addr["region"],
          city:           addr["city"],
          street_address: addr["street_address"],
          gps_address:    addr["gps_address"]
        }
      }
    end

    def save_business_profile(input)
      payload = {
        business_type:       input["business_type"].presence,
        registration_type:   input["registration_type"].presence,
        category:            input["category"].presence,
        employee_range:      input["employee_range"].presence,
        tin:                 input["tin"].presence,
        registration_number: input["registration_number"].presence
      }.compact

      return { error: "No profile fields provided" } if payload.empty?

      result = CoreApiClient.new.update_kyb_profile(@merchant_code, payload)
      if result.success?
        { saved: true, fields: payload.keys }
      else
        { saved: false, error: result.error_message || "Could not save profile" }
      end
    rescue StandardError => e
      { saved: false, error: e.message }
    end

    def save_contact_details(input)
      payload = {
        general_email:     input["general_email"].presence,
        support_email:     input["support_email"].presence,
        disputes_email:    input["disputes_email"].presence,
        phone_number:      input["phone_number"].presence,
        whatsapp_number:   input["whatsapp_number"].presence,
        website_url:       input["website_url"].presence,
        twitter_handle:    input["twitter_handle"].presence,
        facebook_username: input["facebook_username"].presence,
        instagram_handle:  input["instagram_handle"].presence
      }.compact

      return { error: "No contact fields provided" } if payload.empty?

      result = CoreApiClient.new.update_merchant_contact(@merchant_code, payload)
      if result.success?
        { saved: true, fields: payload.keys }
      else
        { saved: false, error: result.error_message || "Could not save contact details" }
      end
    rescue StandardError => e
      { saved: false, error: e.message }
    end

    def save_registered_address(input)
      payload = {
        country:        input["country"].presence,
        region:         input["region"].presence,
        city:           input["city"].presence,
        street_address: input["street_address"].presence,
        gps_address:    input["gps_address"].presence
      }.compact

      return { error: "No address fields provided" } if payload.empty?

      result = CoreApiClient.new.update_merchant_address(@merchant_code, "registered", payload)
      if result.success?
        { saved: true, fields: payload.keys }
      else
        { saved: false, error: result.error_message || "Could not save registered address" }
      end
    rescue StandardError => e
      { saved: false, error: e.message }
    end
  end
end
