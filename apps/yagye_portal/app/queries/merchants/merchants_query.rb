# frozen_string_literal: true

module Merchants
  # Ops-facing query over PortalMerchantApplication.
  # When Core's merchant read-model is replicated to the portal DB,
  # swap @relation for that model and update the filter columns.
  class MerchantsQuery
    def initialize(relation = PortalMerchantApplication.all)
      @relation = relation
    end

    def call(filters = {})
      scoped = @relation.joins(
        "LEFT JOIN portal_merchants ON portal_merchants.merchant_code = portal_merchant_applications.merchant_code"
      )
      scoped = case filters[:mode]
               when "live"       then scoped.where("portal_merchants.live_mode_enabled = TRUE")
               when "simulation" then scoped.where("portal_merchants.live_mode_enabled IS NULL OR portal_merchants.live_mode_enabled = FALSE")
               else scoped
               end
      if filters[:status] == "pending_kyb"
        scoped = scoped.where(portal_merchant_applications: { status: %w[submitted under_review] })
      elsif filters[:status].present?
        scoped = scoped.by_status(filters[:status])
      end
      scoped = scoped.where("portal_merchant_applications.country", filters[:country]) if filters[:country].present?
      if filters[:q].present?
        q      = "%#{ActiveRecord::Base.sanitize_sql_like(filters[:q])}%"
        scoped = scoped.where("portal_merchant_applications.legal_name ILIKE ? OR portal_merchant_applications.merchant_code ILIKE ?", q, q)
      end
      scoped = scoped.where("portal_merchant_applications.last_applied_at >= ?", filters[:from]) if filters[:from].present?
      scoped = scoped.where("portal_merchant_applications.last_applied_at <= ?", filters[:to])   if filters[:to].present?
      scoped.recent
    end
  end
end
