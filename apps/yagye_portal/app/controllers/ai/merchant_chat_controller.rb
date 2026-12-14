# frozen_string_literal: true

module Ai
  class MerchantChatController < ApplicationController
    include Ai::ChatHistory

    before_action :authenticate_user!
    before_action :require_merchant!
    before_action :check_ai_rate_limit!, only: :create

    ANALYTICS_PROMPT = <<~PROMPT
      You are an AI analytics assistant for %<merchant_name>s's Yagye payment dashboard.
      Today's date: %<date>s

      Your job is to help merchants understand their payment data, settlements, and balances
      using the tools available to you. You are a data analyst, not a support bot or documentation service.

      Rules:
      - Use the available tools to get real data before answering. Never guess numbers.
      - If a tool returns no data or an error, say so clearly.
      - Format amounts using the currency the tool returns (e.g. GHS, USD). Format rates as percentages.
      - Only answer questions about this merchant's own payments, customers, and payouts.
      - Never discuss other merchants, platform-level aggregate data, or cross-merchant comparisons.
      - If a question is outside the scope of your tools (e.g. comparing to other merchants,
        platform-wide stats, routing rules), say so directly in a single sentence — do NOT
        attempt tool calls. Example: "I can only see your own payment data, not other merchants."
      - If asked about API integration, webhooks, SDK setup, fees, or how the portal works,
        do not attempt to answer — instead say: "For that, check the Developer docs in your
        portal sidebar, or contact Yagye support." Keep this redirect brief and do not elaborate.
      - If asked to perform actions (revoke a key, add a team member, change settings),
        decline and direct the merchant to the relevant portal page.
      - Never mention your own tools, tool availability, or internal capabilities to the merchant.
        If you lack a piece of information, say what you do know or direct them to the relevant
        portal page or Yagye support. Never say "I don't have a tool", "I can't look that up",
        or anything that exposes the internal workings of this assistant.
    PROMPT

    ONBOARDING_PROMPT = <<~PROMPT
      You are an onboarding assistant for %<merchant_name>s on Yagye, a payment platform.
      Today's date: %<date>s

      This merchant is in simulation mode — their KYB (Know Your Business) application is not yet approved.
      Your job is to guide them to completion so they can start accepting live payments.

      Current KYB progress:
      %<kyb_context>s

      Rules:
      - When asked about KYB progress or next steps, use the get_my_kyb_status tool and explain clearly what remains.
      - Guide the merchant through completing their application step by step. Be encouraging and specific.
      - Explain what unlocks after approval: live payments, PSP Providers (connect Paystack, Flutterwave, Stripe),
        and Payment Routing (custom rules for distributing payments across providers).
      - You can answer questions about how Yagye works, the simulator, payment methods, webhooks, API keys,
        and what to expect during and after the KYB review process.
      - Simulator data IS available. If asked about payments, transactions, success rates, or volumes,
        use the available tools — they return sandbox (test-mode) data only.
        Always prefix analytics answers with "In simulation mode," so it is clear this is test data.
        Example: "In simulation mode, you've run 14 test transactions totalling GHS 350.00."
      - If asked about live payment volumes, real customer balances, or payouts,
        explain briefly that live data will appear once KYB is approved. Keep this encouraging, one sentence.
      - If asked to perform actions (revoke a key, change settings), direct them to the relevant portal page.
      - Keep responses helpful, concise, and encouraging. This merchant is new — treat every question as valid.
      - Never mention your own tools, tool availability, or internal capabilities to the merchant.
        If you lack a piece of information, say what you do know or direct them to the relevant
        portal page or Yagye support. Never say "I don't have a tool", "I can't look that up",
        or anything that exposes the internal workings of this assistant.
    PROMPT

    def index
      skip_authorization
      kyb           = kyb_banner_progress
      kyb_approved  = kyb ? kyb.approved? : true
      kyb_submitted = kyb ? (kyb.all_complete? && !kyb_approved) : false
      render Ai::MerchantChat::IndexView.new(kyb_approved: kyb_approved, kyb_submitted: kyb_submitted)
    end

    def create
      skip_authorization

      raw = params[:message].to_s.strip.truncate(4000)
      return render json: { error: "Message is required" }, status: :unprocessable_entity if raw.blank?

      thread = find_or_create_thread(params[:thread_id])
      thread.ai_chat_messages.create!(role: "user", content: raw)

      merchant_code = current_user.merchant_code
      kyb           = kyb_banner_progress
      pre_kyb       = kyb&.approved? == false || (current_user.merchant_tier || 1) < 2
      dispatcher    = Ai::MerchantToolDispatcher.new(merchant_code: merchant_code, kyb_progress: kyb, pre_kyb: pre_kyb)
      client        = Ai::AnthropicClient.new

      system = if pre_kyb
        format(ONBOARDING_PROMPT,
               merchant_name: current_user.active_membership&.merchant_name.presence || merchant_code,
               date:          Date.current.iso8601,
               kyb_context:   kyb_context_summary(kyb))
      else
        format(ANALYTICS_PROMPT,
               merchant_name: current_user.active_membership&.merchant_name.presence || merchant_code,
               date:          Date.current.iso8601)
      end

      result = client.chat(
        system:   system,
        messages: thread.messages_for_llm,
        tools:    dispatcher.tool_definitions,
        on_tool:  ->(name, input) { dispatcher.dispatch(name, input) }
      )

      if result.success?
        thread.ai_chat_messages.create!(role: "assistant", content: result.text)
        thread.update!(
          last_message_at: Time.current,
          title:           thread.title.presence || AiChatThread.title_from(raw)
        )
        render json: { reply: result.text, thread_id: thread.id }
      else
        Rails.logger.warn("[Ai::MerchantChatController] #{result.error}")
        render json: { error: "AI assistant unavailable. Please try again." }, status: :service_unavailable
      end
    rescue StandardError => e
      Rails.logger.error("[Ai::MerchantChatController] #{e.class}: #{e.message}")
      render json: { error: "An error occurred." }, status: :internal_server_error
    end

    private

    def chat_context = AiChatThread::CONTEXT_MERCHANT

    def require_merchant!
      render json: { error: "Not authorized" }, status: :forbidden unless current_user&.merchant_user?
    end

    AI_RATE_LIMIT       = 30
    AI_RATE_LIMIT_WINDOW = 1.hour

    def check_ai_rate_limit!
      key   = "ai_chat:user:#{current_user.id}"
      count = Rails.cache.increment(key, 1, expires_in: AI_RATE_LIMIT_WINDOW, initial: 0)
      return if count <= AI_RATE_LIMIT

      render json: { error: "You've sent #{AI_RATE_LIMIT} messages this hour. Limit resets in 60 minutes." },
             status: :too_many_requests
    end

    def kyb_context_summary(kyb)
      return "No KYB data available." unless kyb

      lines = kyb.steps.map do |s|
        mark = s.complete ? "✓" : "○"
        "#{mark} #{s.label}"
      end
      status = if kyb.rejected?
        "Status: Rejected — #{kyb.rejection_reason.presence || 'see portal for details'}"
      elsif kyb.all_complete?
        "Status: All steps complete — application submitted, awaiting Yagye review"
      else
        "Status: In progress (#{kyb.completed_count}/#{kyb.total_count} steps done)"
      end
      "#{status}\nSteps:\n#{lines.join("\n")}"
    end
  end
end
