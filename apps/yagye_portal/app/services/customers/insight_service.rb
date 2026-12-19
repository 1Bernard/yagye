# frozen_string_literal: true

module Customers
  # Generates an on-demand AI narrative for a single customer and upserts the
  # result into customer_ai_insights. Returns the record or nil on failure.
  class InsightService
    MODEL_VERSION = "haiku-narrative-v1"

    SYSTEM_PROMPT = <<~PROMPT.strip
      You are a concise customer analyst for Yagye, a mobile money payment platform in Ghana.
      Analyse a merchant's customer's payment behaviour and provide a short, actionable narrative
      for the merchant. Write in second-person ("Your customer..."). Be specific and direct.
      End with a JSON block of 2-3 suggested actions:
      ===ACTIONS===
      [{"action": "<short label>", "description": "<one sentence>"}]
    PROMPT

    def initialize(merchant_code:, customer:, behaviour:, stat:)
      @merchant_code = merchant_code
      @customer      = customer || {}
      @behaviour     = behaviour || {}
      @stat          = stat || {}
    end

    def call
      record = CustomerAiInsight.find_or_initialize_by(
        merchant_code: @merchant_code,
        customer_id:   @customer["id"]
      )

      return record unless record.new_record? || record.stale?

      result = Ai::AnthropicClient.new.chat(
        system:   SYSTEM_PROMPT,
        messages: [ { role: "user", content: build_context } ]
      )

      unless result.success?
        Rails.logger.error("[Customers::InsightService] LLM error for customer #{@customer['id']}: #{result.error}")
        return nil
      end

      content, actions = parse_response(result.text)
      return nil unless content.present?

      record.update!(
        content:           content,
        suggested_actions: actions,
        model_version:     MODEL_VERSION,
        generated_at:      Time.current
      )
      record
    rescue StandardError => e
      Rails.logger.error("[Customers::InsightService] Error: #{e.message}")
      nil
    end

    private

    def build_context
      b   = @behaviour
      vol = (@stat[:volumes] || {}).filter_map { |cur, v| "#{v.to_i / 100} #{cur}" if v.to_i.positive? }.join(", ")

      <<~CTX.strip
        Customer ID: #{@customer['id']}
        Name: #{@customer['name'] || 'Unknown'}
        Last payment: #{b['last_payment_at']&.then { |d| "#{Date.parse(d).strftime('%d %b %Y')} (#{b['days_since_last_payment']}d ago)" } || 'never'}
        Volume trend: #{b['clv_trend'] || 'unknown'}
        Payments (30d / 90d / all): #{b['payment_count_30d']} / #{b['payment_count_90d']} / #{b['payment_count_total']}
        Total spend: #{vol.present? ? vol : 'unknown'}
        Preferred method: #{b['preferred_method'] || 'unknown'}
        Lapsed (60d+ silent): #{b['is_lapsed'] ? 'yes' : 'no'}
        Churn risk: #{b['churn_risk'] || 'unknown'} (score: #{b['churn_score']})
        Invoice response rate: #{b['invoice_response_rate']&.then { |r| "#{(r.to_f * 100).round}%" } || 'n/a'}

        Write a 2-3 sentence insight for the merchant about this customer. Then provide suggested actions.
      CTX
    end

    def parse_response(text)
      parts   = text.to_s.split("===ACTIONS===", 2)
      content = parts[0].strip
      actions = []

      if parts[1].present?
        json_text = parts[1].gsub(/\A```(?:json)?\s*/i, "").gsub(/\s*```\z/, "").strip
        parsed    = JSON.parse(json_text)
        actions   = parsed if parsed.is_a?(Array)
      end

      [ content, actions ]
    rescue JSON::ParserError
      [ content, [] ]
    end
  end
end
