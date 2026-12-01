# frozen_string_literal: true

module Acl
  # Translates a raw Core lead event payload into Portal's model language.
  class CoreLeadEvent
    def initialize(payload)
      @p = payload
    end

    def valid? = lead_code.present? && email.present?

    def event_type   = @p["event_type"]
    def event_id     = @p["event_id"].presence || lead_code
    def lead_code    = @p["lead_code"].presence || @p["public_id"]
    def email        = @p["email"]
    def first_name   = @p["first_name"]
    def last_name    = @p["last_name"]
    def phone        = @p["phone"]
    def country      = @p["country"]
    def revenue_band = @p["revenue_band"]
    def job_level    = @p["job_level"]
    def job_function = @p["job_function"]
    def use_case     = @p["use_case"]
    def website_url  = @p["website_url"]
    def notes        = @p["notes"]
    def marketing_opt_in = @p["marketing_opt_in"] || false
    def source       = @p["source"] || "web_form"
  end
end
