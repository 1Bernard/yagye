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
      when "get_kyb_status"         then get_kyb_status
      when "save_business_profile"  then save_business_profile(input)
      when "save_contact_details"   then save_contact_details(input)
      else { error: "unknown tool: #{tool_name}" }
      end
    end

    def tool_definitions
      [
        {
          name: "get_kyb_status",
          description: "Returns the merchant's current KYB verification status and step-by-step progress.",
          input_schema: { type: "object", properties: {} }
        },
        {
          name: "save_business_profile",
          description: "Saves the merchant's business profile information. Call this once you have enough details from the conversation. Omit fields the merchant has not provided.",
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
                description: "Business category — must be one of: ecommerce_retail, food_beverage, professional_services, education, healthcare, travel_hospitality, entertainment_media, nonprofit, other"
              },
              tin:                 { type: "string", description: "Tax Identification Number (TIN)" },
              registration_number: { type: "string", description: "Business registration certificate number" }
            }
          }
        },
        {
          name: "save_contact_details",
          description: "Saves the merchant's business contact information. Call this once you have an email or phone number.",
          input_schema: {
            type: "object",
            properties: {
              general_email: { type: "string", description: "Main business email address" },
              phone_number:  { type: "string", description: "Business phone number (NOT an MSISDN for payments)" },
              website_url:   { type: "string", description: "Business website URL" }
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

      m = @kyb_progress.merchant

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
          tin:                 m["tin"],
          registration_number: m["registration_number"]
        }
      }
    end

    def save_business_profile(input)
      payload = {
        business_type:       input["business_type"].presence,
        registration_type:   input["registration_type"].presence,
        category:            input["category"].presence,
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
        general_email: input["general_email"].presence,
        phone_number:  input["phone_number"].presence,
        website_url:   input["website_url"].presence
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
  end
end
