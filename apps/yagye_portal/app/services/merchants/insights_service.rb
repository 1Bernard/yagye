# frozen_string_literal: true

module Merchants
  # Generates AI merchant insights via the configured LLM provider and upserts
  # the result into merchant_ai_insights. Returns the record or nil on failure.
  class InsightsService
    MODEL_VERSION = "haiku-rule-v1"

    SYSTEM_PROMPT = <<~PROMPT.strip
      You are a concise merchant advisor for Yagye, a mobile money payment platform in Ghana.
      Analyse the merchant's payment data and generate actionable insights.
      Respond ONLY with a valid JSON array of 3-4 insight objects. No markdown, no explanation.
      Each object must have exactly: "category" (one of: Churn risk, Revenue, Operations, Growth),
      "headline" (one sentence, max 12 words), "body" (1-2 sentences, specific and actionable).
    PROMPT

    def initialize(merchant_code:, merchant_name:, stat:, at_risk_customers: [])
      @merchant_code    = merchant_code
      @merchant_name    = merchant_name
      @stat             = stat || {}
      @at_risk_customers = at_risk_customers
    end

    def call
      context = build_context
      result  = Ai::AnthropicClient.new.chat(
        system:    SYSTEM_PROMPT,
        messages:  [ { role: "user", content: context } ],
        json_mode: true
      )

      unless result.success?
        Rails.logger.error("[Merchants::InsightsService] LLM error for #{@merchant_code}: #{result.error}")
        return nil
      end

      insights = parse_insights(result.text)
      return nil if insights.empty?

      record = MerchantAiInsight.find_or_initialize_by(merchant_code: @merchant_code)
      record.update!(
        insights:      insights,
        model_version: MODEL_VERSION,
        generated_at:  Time.current
      )
      record
    rescue StandardError => e
      Rails.logger.error("[Merchants::InsightsService] Error for #{@merchant_code}: #{e.message}")
      nil
    end

    private

    def build_context
      vol     = @stat[:volume].to_i
      tx      = @stat[:tx_count].to_i
      rate    = @stat[:success_rate]
      lapsed  = @stat[:lapsed_count].to_i
      at_risk = @at_risk_customers.length

      names = @at_risk_customers.first(3).filter_map { |c| c["name"]&.presence }.join(", ")
      names_note = names.present? ? " (#{names})" : ""

      <<~CTX.strip
        Merchant: #{@merchant_name}
        30-day volume: #{vol > 0 ? "GHS #{vol / 100}" : 'no data'}
        30-day transactions: #{tx}
        Success rate: #{rate ? "#{(rate.to_f * 100).round(1)}%" : 'unknown'}
        Lapsed customers (60d+ silent): #{lapsed}
        High churn risk customers: #{at_risk}#{names_note}
        Primary payment method: #{@stat[:primary_method] || 'mobile_money'}

        Generate 3-4 merchant insights based on this data.
      CTX
    end

    def parse_insights(text)
      json_text = text.to_s.gsub(/\A```(?:json)?\s*/i, "").gsub(/\s*```\z/, "").strip
      parsed    = JSON.parse(json_text)
      return [] unless parsed.is_a?(Array)

      parsed.select { |i| i.is_a?(Hash) && i["category"] && i["headline"] && i["body"] }
    rescue JSON::ParserError => e
      Rails.logger.warn("[Merchants::InsightsService] JSON parse error: #{e.message}")
      []
    end
  end
end
