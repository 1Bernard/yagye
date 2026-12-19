# frozen_string_literal: true

module Merchants
  class InsightsRefreshJob < ApplicationJob
    queue_as :default

    def perform
      merchant_codes = MerchantMembership.select(:merchant_code).distinct.pluck(:merchant_code).compact
      api            = CoreApiClient.new

      merchant_codes.each do |code|
        generate_for(code, api)
      rescue StandardError => e
        Rails.logger.error("[Merchants::InsightsRefreshJob] Failed for #{code}: #{e.message}")
      end
    end

    private

    def generate_for(code, api)
      customers_res = api.list_customers(merchant_code: code)
      customers     = customers_res.success? ? (customers_res.body["data"] || []) : []

      at_risk = customers.select do |c|
        beh_res = api.get_customer_behaviour(c["id"])
        next false unless beh_res.success?
        beh = beh_res.body
        beh["churn_risk"] == "high" || beh["is_lapsed"]
      end

      stat = build_merchant_stat(customers, api, code)

      merchant_name = MerchantMembership.where(merchant_code: code)
                                        .select(:merchant_name)
                                        .first&.merchant_name || code

      Merchants::InsightsService.new(
        merchant_code:    code,
        merchant_name:    merchant_name,
        stat:             stat,
        at_risk_customers: at_risk
      ).call
    end

    def build_merchant_stat(customers, api, code)
      {}
    end
  end
end
