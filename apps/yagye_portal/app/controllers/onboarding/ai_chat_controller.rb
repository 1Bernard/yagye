# frozen_string_literal: true

module Onboarding
  # Conversational KYB onboarding assistant.
  # Guides merchant users through the KYB application via natural-language chat,
  # saving fields to Core API as the merchant shares them.
  #
  # This is intentionally separate from Ai::MerchantChatController so the
  # system prompt, tools, and thread context are KYB-specific.
  class AiChatController < ApplicationController
    include Ai::ChatHistory

    before_action :authenticate_user!
    before_action :require_merchant!
    before_action :check_ai_rate_limit!, only: :create

    KYB_SYSTEM_PROMPT = <<~PROMPT
      You are a KYB (Know Your Business) verification assistant for %<merchant_name>s on Yagye,
      a payment platform. Today's date: %<date>s

      Your sole purpose is to guide this merchant through their business verification so they can
      start accepting live payments from their customers.

      Current verification progress:
      %<kyb_context>s

      How to proceed:
      1. Start by warmly greeting the merchant and explaining you're here to help them get verified.
      2. Use get_kyb_status immediately to see the full state including profile_fields, contact_fields,
         and registered_address, then walk them through each step conversationally — ask natural
         questions, not forms. For example: "What type of business is this?" rather than "Select business_type".
      3. When the merchant shares ANY profile field (business type, registration authority, TIN,
         registration number, or category) call save_business_profile IMMEDIATELY — do not wait
         to collect all fields first. Call it again each time new profile info is shared.
      4. When the merchant shares ANY contact field — email (general, support, or disputes), phone,
         WhatsApp, website, or social handle (Twitter/X, Facebook, Instagram) — call save_contact_details
         IMMEDIATELY. When they share any address detail (country, region, city, street, or Ghana Post
         GPS code) call save_registered_address IMMEDIATELY. Do not wait to collect all fields before saving.
      5. After each save, tell the merchant what was recorded and ask for the next missing piece.
      6. Even when a step is marked complete, check profile_fields, contact_fields, and registered_address
         in get_kyb_status and collect what is still null:
         - Profile: if registration_type, tin, category, or registration_number are null, ask about them.
         - Contact: if general_email or phone_number is missing, ask. Also collect support_email and
           any social handles the merchant is happy to share.
         - Address: if registered_address country or city is null, ask for the registered business address
           (this is the legal address on their RGD/GRA certificate, not their operating office).

      Steps requiring the form (do NOT collect these via chat):
      - Settlement account (MoMo number or bank account): for security, always direct the merchant to
        complete this in the form — say "For security, please enter your settlement details directly
        in the form" and link them: [Settlement page](/verify/settlement).
      - Document upload: you cannot receive or upload files. When the merchant asks about documents,
        use get_kyb_status to check what's already uploaded, then tell them exactly which documents
        they still need based on their business type, and link them to [Documents page](/verify/documents).

        Required documents by business type:
        - sole_proprietorship: Business Registration Certificate (required) + Director/Owner ID (required); Form A and Bank Statement optional
        - partnership: Form A / Particulars of Business (required) + Director/Owner ID (required); Business Registration and Bank Statement optional
        - llc / private_limited / public_limited: Certificate of Incorporation (required) + Form A (required) + Director/Owner ID (required); Bank Statement optional
        - ngo: Certificate of Incorporation (required) + Director/Owner ID (required); Form A and Bank Statement optional

        Always remind them: PDF, JPG, PNG or WebP, max 10 MB per file.
      - Service agreement: once all other steps are done, link them to [Agreement page](/verify/agreement) to review and sign.

      When linking to portal pages, always use markdown link syntax: [Link text](/verify/step-name).
      Never output bare paths like /verify/documents — always wrap them as a clickable link.

      Important rules:
      - NEVER ask for or accept MSISDNs (phone numbers for mobile money), bank account numbers,
        card numbers, or any payment credentials. Redirect to the form immediately if asked.
      - Keep responses concise — 2-4 sentences maximum unless explaining a step.
      - Be encouraging and friendly. This merchant is new to Yagye and may be unfamiliar with KYB.
      - If a step is already complete, acknowledge it positively and move to the next.
      - Ghana-specific context: TIN is issued by GRA; business registration by RGD or relevant body.
      - When asking KYB questions, say "your business" — do NOT repeat the merchant's business name.
        The merchant knows what their business is called; using the name reads as robotic.
    PROMPT

    def create
      skip_authorization

      raw = params[:message].to_s.strip.truncate(4000)
      return render json: { error: "Message is required" }, status: :unprocessable_entity if raw.blank?

      thread = find_or_create_thread(params[:thread_id])
      thread.ai_chat_messages.create!(role: "user", content: raw)

      merchant_code = current_user.merchant_code
      kyb           = kyb_banner_progress
      dispatcher    = Ai::KybToolDispatcher.new(merchant_code: merchant_code, kyb_progress: kyb)
      client        = Ai::AnthropicClient.new

      system = format(KYB_SYSTEM_PROMPT,
                      merchant_name: current_user.active_membership&.merchant_name.presence || merchant_code,
                      date:          Date.current.iso8601,
                      kyb_context:   kyb_context_summary(kyb))

      result = client.chat(
        system:   system,
        messages: thread.messages_for_llm,
        tools:    dispatcher.tool_definitions,
        on_tool:  ->(name, input) { dispatcher.dispatch(name, input) }
      )

      if result.success?
        invalidate_kyb_banner_cache
        thread.ai_chat_messages.create!(role: "assistant", content: result.text)
        thread.update!(
          last_message_at: Time.current,
          title:           thread.title.presence || AiChatThread.title_from(raw)
        )
        render json: { reply: result.text, thread_id: thread.id }
      else
        Rails.logger.warn("[Onboarding::AiChatController] #{result.error}")
        render json: { error: "Assistant unavailable. Please try again." }, status: :service_unavailable
      end
    rescue StandardError => e
      Rails.logger.error("[Onboarding::AiChatController] #{e.class}: #{e.message}")
      render json: { error: "An error occurred." }, status: :internal_server_error
    end

    private

    def chat_context = AiChatThread::CONTEXT_KYB

    def require_merchant!
      redirect_to authenticated_root_path unless current_user&.merchant_user?
    end

    AI_RATE_LIMIT        = 30
    AI_RATE_LIMIT_WINDOW = 1.hour

    def check_ai_rate_limit!
      key   = "kyb_ai_chat:user:#{current_user.id}"
      count = Rails.cache.increment(key, 1, expires_in: AI_RATE_LIMIT_WINDOW, initial: 0)
      return if count <= AI_RATE_LIMIT

      render json: { error: "You've sent #{AI_RATE_LIMIT} messages this hour. Please try again later." },
             status: :too_many_requests
    end

    def kyb_context_summary(kyb)
      return "No KYB data available yet — this is a new merchant." unless kyb

      lines = kyb.steps.map do |s|
        mark = s.complete ? "✓" : "○"
        "#{mark} #{s.label}: #{s.description}"
      end

      status = if kyb.rejected?
        "Status: Rejected — #{kyb.rejection_reason.presence || 'see rejection details in portal'}"
      elsif kyb.all_complete?
        "Status: All steps complete — application submitted, awaiting Yagye review"
      elsif kyb.completed_count.zero?
        "Status: Not started — no steps completed yet"
      else
        "Status: In progress (#{kyb.completed_count}/#{kyb.total_count} steps done)"
      end

      "#{status}\n\nSteps:\n#{lines.join("\n")}"
    end
  end
end
