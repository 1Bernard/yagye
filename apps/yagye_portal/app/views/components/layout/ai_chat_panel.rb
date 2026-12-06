# frozen_string_literal: true

module Layout
  class AiChatPanel < ApplicationComponent
    include UI::Theme

    OPS_SUGGESTIONS = [
      { icon: :trending_up,   label: "Payment volume this month", desc: "Gross & net totals across merchants" },
      { icon: :check_circle,  label: "Provider health check",     desc: "Live MoMo & PSP success rates"       },
      { icon: :trending_down, label: "Failed payments today",     desc: "Top failure codes and affected rails" },
      { icon: :swap,          label: "MoMo vs card split",        desc: "Channel share by volume"             },
      { icon: :bank,          label: "Stuck settlements",         desc: "Batches awaiting disbursement"       },
      { icon: :shield,        label: "Risk flag summary",         desc: "Open screening hits & review queue"  }
    ].freeze

    MERCHANT_SUGGESTIONS = [
      { icon: :trending_up,   label: "Volume this month",         desc: "Cleared gross & net revenue"         },
      { icon: :trending_down, label: "Failed payments today",     desc: "What failed and why"                 },
      { icon: :wallet,        label: "Current payout balance",    desc: "Available funds ready to settle"     },
      { icon: :calendar,      label: "Next settlement date",      desc: "Upcoming batch & disbursement"       },
      { icon: :check_circle,  label: "Success rate this week",    desc: "Completion rate across channels"     },
      { icon: :swap,          label: "Payment method split",      desc: "MoMo vs card vs bank breakdown"      }
    ].freeze

    ONBOARDING_SUGGESTIONS = [
      { icon: :shield,        label: "What's my KYB status?",     desc: "See which steps are done and what's next" },
      { icon: :check_circle,  label: "What do I need to submit?", desc: "Documents and info required for approval"  },
      { icon: :layers,        label: "What unlocks after KYB?",   desc: "PSP Providers, routing, live payments"     },
      { icon: :hash,          label: "How do I test a payment?",  desc: "Using the simulator before going live"     },
      { icon: :clock,         label: "How long does review take?", desc: "Typical KYB review timeline"              },
      { icon: :arrow_right,   label: "How do I go live?",         desc: "Steps from approval to first real payment" }
    ].freeze

    PENDING_REVIEW_SUGGESTIONS = [
      { icon: :clock,         label: "How long does review take?",   desc: "Typical KYB review timeline"               },
      { icon: :hash,          label: "How do I test a payment?",     desc: "Use the simulator while you wait"           },
      { icon: :layers,        label: "What unlocks after approval?", desc: "PSP providers, routing, live payments"      },
      { icon: :check_circle,  label: "What was submitted?",         desc: "Review your application details"             },
      { icon: :mail,          label: "Will I be notified?",         desc: "How Yagye contacts you with updates"         },
      { icon: :arrow_right,   label: "What's next after approval?", desc: "Steps from approval to your first payment"  }
    ].freeze

    def initialize(user:, kyb_approved: true, kyb_submitted: false)
      @user          = user
      @kyb_approved  = kyb_approved
      @kyb_submitted = kyb_submitted
    end

    def view_template
      is_ops         = @user.internal_staff?
      @pre_kyb       = !is_ops && !@kyb_approved && !@kyb_submitted
      pre_kyb        = @pre_kyb
      in_review      = !is_ops && !@kyb_approved && @kyb_submitted
      chat_url       = if is_ops then "/ai/ops-chat"
      elsif pre_kyb then "/onboarding/ai-assist"
      else "/ai/chat"
      end
      first_name     = @user.full_name.to_s.split.first.presence || "there"
      greeting       = if is_ops
        "Analyze payments, check provider health, review risk flags, and more."
      elsif pre_kyb
        "Complete your KYB application to start accepting live payments."
      elsif in_review
        "Your application is submitted and under review. Typically takes 2–3 business days."
      else
        "Check balances, review payments, and understand your activity."
      end
      suggestions    = if is_ops
        OPS_SUGGESTIONS
      elsif pre_kyb
        ONBOARDING_SUGGESTIONS
      elsif in_review
        PENDING_REVIEW_SUGGESTIONS
      else
        MERCHANT_SUGGESTIONS
      end
      placeholder    = "Ask Yagye AI anything…"

      div(id: "ai-chat-panel",
          data: { controller: "ai-chat",
                  turbo_permanent: "",
                  ai_chat_chat_url_value: chat_url,
                  action: "ai:toggle@window->ai-chat#toggle keydown.esc@window->ai-chat#close" }) do
        # Panel — no backdrop overlay; sits alongside content as a persistent sidebar
        div(class: "fixed top-0 right-0 bottom-0 w-full sm:w-[420px] z-[70] flex flex-col " \
                   "translate-x-full transition-transform duration-300 ease-out bg-white overflow-hidden",
            style: "border-left:1px solid #{BORDER}",
            data: { ai_chat_target: "panel" }) do
          header_section
          chat_screen(first_name, greeting, suggestions, placeholder)
          thread_screen
        end
      end
    end

    private

    # ── Header ────────────────────────────────────────────────────────────────

    def header_section
      div(class: "flex-shrink-0 flex items-center justify-between px-4 h-[56px]",
          style: "border-bottom:1px solid #{BORDER};background:#{CARD_BG}") do
        # Left: Yagye AI identity
        div(class: "flex items-center gap-2.5 min-w-0",
            data: { ai_chat_target: "header" }) do
          div(class: "w-7 h-7 rounded-lg flex items-center justify-center flex-shrink-0",
              style: "background:rgba(61,71,245,0.09);color:#3D47F5") do
            span(class: "flex w-[14px] h-[14px]") { render UI::Icon.new(:sparkles, class: "w-full h-full") }
          end
          div(class: "flex items-center gap-2 min-w-0") do
            span(style: "font-size:13.5px;font-weight:700;color:#{INK};letter-spacing:-0.01em") do
              plain "Yagye AI"
            end
            span(style: "font-size:10px;font-weight:600;color:#3D47F5;background:rgba(61,71,245,0.08);" \
                        "padding:1.5px 6px;border-radius:9999px;line-height:1.2") do
              plain "Assistant"
            end
          end
        end

        # Right: New chat · History · Close
        div(class: "flex items-center gap-1 flex-shrink-0") do
          button(type: "button",
                 class: "topbar-icon-btn w-7 h-7 rounded-lg flex items-center justify-center",
                 style: "color:#{MUTED_TEXT}",
                 title: "New conversation",
                 data: { action: "click->ai-chat#newChat" }) do
            span(class: "flex w-[13.5px] h-[13.5px]") { render UI::Icon.new(:plus, class: "w-full h-full") }
          end

          button(type: "button",
                 class: "topbar-icon-btn w-7 h-7 rounded-lg flex items-center justify-center",
                 style: "color:#{MUTED_TEXT}",
                 title: "Conversation history",
                 data: { action: "click->ai-chat#showThreads" }) do
            span(class: "flex w-[13.5px] h-[13.5px]") { render UI::Icon.new(:clock, class: "w-full h-full") }
          end

          button(type: "button",
                 class: "topbar-icon-btn w-7 h-7 rounded-lg flex items-center justify-center",
                 style: "color:#{MUTED_TEXT}",
                 title: "Close",
                 data: { action: "click->ai-chat#close" }) do
            span(class: "flex w-[14px] h-[14px]") { render UI::Icon.new(:x, class: "w-full h-full") }
          end
        end
      end
    end

    # ── Chat screen (default) ─────────────────────────────────────────────────

    def chat_screen(first_name, greeting, suggestions, placeholder)
      div(class: "flex-1 flex flex-col min-h-0",
          data: { ai_chat_target: "chatScreen" }) do
        messages_section(first_name, greeting, suggestions)
        input_section(placeholder)
      end
    end

    def messages_section(first_name, greeting, suggestions)
      div(class: "flex-1 overflow-y-auto pt-4",
          style: "scroll-behavior:smooth",
          data: { ai_chat_target: "messages" }) do
        div(class: "flex flex-col px-5 pt-5 pb-6",
            data: { ai_chat_target: "welcome" }) do
          # Hero badge + greeting (centered to match full-screen AI view)
          div(class: "flex flex-col items-center text-center mb-6") do
            div(class: "w-10 h-10 rounded-2xl flex items-center justify-center mb-4",
                style: "background:linear-gradient(135deg, rgba(61,71,245,0.12) 0%, rgba(99,102,241,0.06) 100%);" \
                       "border:1px solid rgba(61,71,245,0.16);color:#3D47F5") do
              span(class: "flex w-[18px] h-[18px]") { render UI::Icon.new(:sparkles, class: "w-full h-full") }
            end

            p(style: "font-size:13px;font-weight:500;color:#{MUTED_TEXT};margin-bottom:2px") do
              plain "Hi #{first_name},"
            end
            p(style: "font-family:'Plus Jakarta Sans',sans-serif;font-size:20px;font-weight:700;" \
                     "color:#{INK};letter-spacing:-0.025em;line-height:1.2;margin-bottom:6px") do
              plain "How can I help today?"
            end
            p(style: "font-size:12.5px;line-height:1.5;color:#{MUTED_TEXT};max-width:320px") do
              plain greeting
            end

            if @pre_kyb
              a(href: "/verify",
                style: "display:inline-flex;align-items:center;gap:6px;margin-top:14px;" \
                       "background:#3D47F5;color:white;font-size:12.5px;font-weight:600;" \
                       "border-radius:10px;padding:9px 16px;text-decoration:none;" \
                       "box-shadow:0 2px 8px rgba(61,71,245,0.25)") do
                plain "Complete your application"
                span(style: "font-size:14px;line-height:1") { plain "→" }
              end
            end
          end

          # Suggested prompts section
          p(style: "font-size:10.5px;font-weight:700;text-transform:uppercase;letter-spacing:0.08em;" \
                   "color:#{SUBTLE_TEXT};margin-bottom:8px") do
            plain "Suggested prompts"
          end

          div(class: "flex flex-col gap-1.5 w-full") do
            suggestions.each do |s|
              button(type: "button",
                     class: "ai-suggestion-chip group flex items-center justify-between gap-3 px-3.5 py-2.5 rounded-xl transition-all text-left cursor-pointer",
                     style: "border:1px solid #{BORDER};background:#{SURFACE};color:#{INK}",
                     data: { action: "click->ai-chat#suggest",
                             ai_chat_text_param: s[:label] }) do
                div(class: "flex items-center gap-3 min-w-0") do
                  div(class: "w-7 h-7 rounded-lg flex items-center justify-center flex-shrink-0",
                      style: "background:#{CARD_BG};border:1px solid #{BORDER};color:#3D47F5") do
                    span(class: "flex w-[13px] h-[13px]") { render UI::Icon.new(s[:icon], class: "w-full h-full") }
                  end
                  div(class: "min-w-0") do
                    p(style: "font-size:12.5px;font-weight:600;color:#{INK};line-height:1.25") { plain s[:label] }
                    p(style: "font-size:11px;color:#{MUTED_TEXT};line-height:1.25;margin-top:1px",
                      class: "truncate") { plain s[:desc] }
                  end
                end
                span(class: "flex w-[12px] h-[12px] flex-shrink-0 opacity-40 group-hover:opacity-100 group-hover:translate-x-0.5 transition-all",
                     style: "color:#{MUTED_TEXT}") do
                  render UI::Icon.new(:arrow_right, class: "w-full h-full")
                end
              end
            end
          end
        end
      end
    end

    def input_section(placeholder)
      div(class: "flex-shrink-0 px-4 pb-4 pt-3",
          style: "border-top:1px solid #{BORDER};background:#{CARD_BG}") do
        # CSV file chip — hidden until a file is chosen
        div(class: "hidden mb-2",
            data: { ai_chat_target: "fileChip" }) do
          div(class: "flex items-center gap-2 px-3 py-1.5 rounded-[10px] w-fit",
              style: "background:#{SURFACE};border:1px solid #{BORDER_MED}") do
            span(class: "flex-shrink-0 flex w-[12px] h-[12px]",
                 style: "color:#3D47F5") { render UI::Icon.new(:paperclip, class: "w-full h-full") }
            span(class: "text-[11.5px] font-medium max-w-[240px] truncate",
                 style: "color:#{BODY_TEXT}",
                 data: { ai_chat_target: "fileLabel" }) { }
            button(type: "button",
                   class: "flex-shrink-0 flex w-[12px] h-[12px] ml-1 hover:opacity-80 cursor-pointer",
                   style: "color:#{MUTED_TEXT};background:none;border:0;padding:0",
                   data: { action: "click->ai-chat#removeFile" }) do
              render UI::Icon.new(:x, class: "w-full h-full")
            end
          end
        end

        form(data: { action: "submit->ai-chat#send",
                     ai_chat_target: "form",
                     turbo: false }) do
          div(class: "ai-input-wrap flex flex-col rounded-2xl transition-all",
              style: "border:1px solid #{BORDER_MED};background:#{SURFACE};padding:10px 12px 8px") do
            textarea(name: "message",
                     rows: 1,
                     placeholder: placeholder,
                     class: "w-full resize-none border-0 bg-transparent text-[13.5px] " \
                            "leading-relaxed placeholder-gray-400 outline-none max-h-[120px]",
                     style: "color:#{INK}",
                     data: { ai_chat_target: "input",
                             action: "keydown->ai-chat#keydown input->ai-chat#autoResizeInput" })

            # Bottom composer action bar
            div(class: "flex items-center justify-between pt-2 mt-1") do
              div(class: "flex items-center gap-1") do
                button(type: "button",
                       class: "topbar-icon-btn inline-flex items-center gap-1.5 px-2 h-7 rounded-lg text-[11.5px] font-medium",
                       style: "color:#{MUTED_TEXT}",
                       title: "Attach CSV data",
                       data: { action: "click->ai-chat#attach" }) do
                  span(class: "flex w-[12.5px] h-[12.5px]") { render UI::Icon.new(:paperclip, class: "w-full h-full") }
                  span { plain "Attach CSV" }
                end
              end

              div(class: "flex items-center gap-2") do
                span(style: "font-size:10.5px;color:#{SUBTLE_TEXT};font-weight:500") { plain "Enter ↵" }
                button(type: "submit",
                       class: "w-7 h-7 rounded-lg flex items-center justify-center transition-all cursor-pointer " \
                              "disabled:opacity-30 disabled:cursor-not-allowed hover:opacity-90",
                       style: "background:#3D47F5;color:#fff;border:0",
                       title: "Send message",
                       data: { ai_chat_target: "submit" }) do
                  span(class: "flex w-[13px] h-[13px]") { render UI::Icon.new(:arrow_up, class: "w-full h-full") }
                end
              end
            end
          end

          input(type: "file", accept: ".csv,text/csv",
                class: "hidden",
                data: { ai_chat_target: "fileInput",
                        action: "change->ai-chat#fileChange" })
        end
      end
    end

    # ── Thread screen ─────────────────────────────────────────────────────────

    def thread_screen
      div(class: "hidden flex-1 flex flex-col min-h-0",
          data: { ai_chat_target: "threadScreen" }) do
        # Thread screen sub-header
        div(class: "flex-shrink-0 flex items-center justify-between px-4 py-2.5",
            style: "border-bottom:1px solid #{BORDER};background:#{SURFACE}") do
          button(type: "button",
                 class: "flex items-center gap-1.5 text-[12.5px] font-medium transition-colors cursor-pointer",
                 style: "color:#{BODY_TEXT};background:none;border:0;padding:0",
                 data: { action: "click->ai-chat#hideThreads" }) do
            span(class: "flex w-[13px] h-[13px]") { render UI::Icon.new(:arrow_left, class: "w-full h-full") }
            plain "Back to chat"
          end
          span(style: "font-size:11.5px;font-weight:600;color:#{MUTED_TEXT}") { plain "Recent conversations" }
        end

        # Thread list (populated by JS)
        div(class: "flex-1 overflow-y-auto py-2",
            data: { ai_chat_target: "threadsList" }) do
          div(class: "flex flex-col gap-1.5 px-3 animate-pulse") do
            3.times do
              div(class: "h-[52px] rounded-xl bg-gray-100")
            end
          end
        end
      end
    end
  end
end
