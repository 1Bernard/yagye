# frozen_string_literal: true

module Ai
  module MerchantChat
    class IndexView < ApplicationComponent
      include UI::Theme

      SUGGESTIONS = [
        { icon: :trending_up,   label: "Payment volume this month", desc: "Cleared gross & net revenue totals"       },
        { icon: :trending_down, label: "Failed payments today",     desc: "What failed today and root causes"        },
        { icon: :wallet,        label: "Current payout balance",    desc: "Available funds ready for settlement"     },
        { icon: :calendar,      label: "Next settlement date",      desc: "Upcoming batch & disbursement schedule"   },
        { icon: :check_circle,  label: "Success rate this week",    desc: "Completion rate across payment channels"  },
        { icon: :swap,          label: "Payment method split",      desc: "MoMo vs card vs bank transfer breakdown"  }
      ].freeze

      ONBOARDING_SUGGESTIONS = [
        { icon: :shield,        label: "What's my KYB status?",      desc: "See which steps are done and what's next" },
        { icon: :check_circle,  label: "What do I need to submit?",  desc: "Documents and info required for approval"  },
        { icon: :layers,        label: "What unlocks after KYB?",    desc: "PSP Providers, routing, live payments"     },
        { icon: :hash,          label: "How do I test a payment?",   desc: "Using the simulator before going live"     },
        { icon: :clock,         label: "How long does review take?", desc: "Typical KYB review timeline"              },
        { icon: :arrow_right,   label: "How do I go live?",          desc: "Steps from approval to first real payment" }
      ].freeze

      PENDING_REVIEW_SUGGESTIONS = [
        { icon: :clock,         label: "How long does review take?",   desc: "Typical KYB review timeline"               },
        { icon: :hash,          label: "How do I test a payment?",     desc: "Use the simulator while you wait"           },
        { icon: :layers,        label: "What unlocks after approval?", desc: "PSP providers, routing, live payments"      },
        { icon: :check_circle,  label: "What was submitted?",         desc: "Review your application details"             },
        { icon: :mail,          label: "Will I be notified?",         desc: "How Yagye contacts you with updates"         },
        { icon: :arrow_right,   label: "What's next after approval?", desc: "Steps from approval to your first payment"  }
      ].freeze

      def initialize(kyb_approved: true, kyb_submitted: false)
        @kyb_approved  = kyb_approved
        @kyb_submitted = kyb_submitted
      end

      def view_template
        render Layout::Shell.new(
          active_nav:      :ai_chat,
          title:           "AI Assistant",
          padded:          false,
          hide_sidebar:    true,
          hide_topbar:     true,
          show_kyb_banner: false
        ) do
          full_page
        end
      end

      private

      def full_page
        div(class: "flex h-full overflow-hidden",
            style: "background:var(--page-bg)",
            data: { controller: "ai-page",
                    ai_page_chat_url_value: ai_merchant_chat_path }) do
          thread_sidebar
          main_area
          right_panel
        end
      end

      # ── Left Thread History Panel ─────────────────────────────────────────────

      def thread_sidebar
        div(class: "w-[264px] flex-shrink-0 flex flex-col h-full",
            style: "background:#{CARD_BG};border-right:1px solid #{BORDER}") do
          sidebar_header
          sidebar_new_chat_btn
          sidebar_search
          sidebar_section_label("Recent conversations")
          sidebar_thread_list
          sidebar_footer
        end
      end

      def sidebar_header
        div(class: "flex items-center justify-between px-4 h-[56px] flex-shrink-0",
            style: "border-bottom:1px solid #{BORDER}") do
          div(class: "flex items-center gap-2.5 min-w-0") do
            div(class: "w-7 h-7 rounded-lg flex items-center justify-center flex-shrink-0",
                style: "background:rgba(61,71,245,0.09);color:#3D47F5") do
              span(class: "flex w-[14px] h-[14px]") { render UI::Icon.new(:sparkles, class: "w-full h-full") }
            end
            span(style: "font-size:14px;font-weight:700;color:#{INK};letter-spacing:-0.015em") do
              plain "Yagye AI"
            end
          end

          a(href: authenticated_root_path,
            class: "topbar-icon-btn inline-flex items-center gap-1.5 px-2.5 h-7 rounded-lg no-underline",
            style: "color:#{MUTED_TEXT};border:1px solid #{BORDER};background:#{SURFACE}",
            title: "Return to portal") do
            span(class: "flex w-[12px] h-[12px]") { render UI::Icon.new(:arrow_left, class: "w-full h-full") }
            span(style: "font-size:11.5px;font-weight:600") { plain "Portal" }
          end
        end
      end

      def sidebar_new_chat_btn
        div(class: "p-3 pb-2") do
          button(type: "button",
                 class: "flex items-center justify-between w-full px-3.5 py-2.5 rounded-xl " \
                        "text-[12.5px] font-semibold transition-all cursor-pointer",
                 style: "background:#{SURFACE};color:#{INK};border:1px solid #{BORDER}",
                 data: { action: "click->ai-page#newChat" }) do
            div(class: "flex items-center gap-2") do
              span(class: "flex w-[13px] h-[13px]", style: "color:#3D47F5") do
                render UI::Icon.new(:sparkles, class: "w-full h-full")
              end
              plain "New chat"
            end
            span(class: "flex w-[12px] h-[12px]", style: "color:#{MUTED_TEXT}") do
              render UI::Icon.new(:plus, class: "w-full h-full")
            end
          end
        end
      end

      def sidebar_search
        div(class: "px-3 pb-2.5") do
          div(class: "flex items-center gap-2 px-3 h-8 rounded-lg",
              style: "background:#{SURFACE};border:1px solid #{BORDER}") do
            span(class: "flex-shrink-0 flex w-[12px] h-[12px]",
                 style: "color:#{SUBTLE_TEXT}") do
              render UI::Icon.new(:search, class: "w-full h-full")
            end
            input(type: "text",
                  placeholder: "Filter threads…",
                  class: "flex-1 bg-transparent border-0 outline-none text-[12px] " \
                         "placeholder-gray-400 min-w-0",
                  style: "color:#{BODY_TEXT}",
                  data: { ai_page_target: "searchInput",
                          action: "input->ai-page#filterThreads" })
          end
        end
      end

      def sidebar_section_label(text)
        div(class: "px-4 pt-1 pb-1.5") do
          p(style: "font-size:10px;font-weight:700;text-transform:uppercase;letter-spacing:0.08em;color:#{SUBTLE_TEXT}") do
            plain text
          end
        end
      end

      def sidebar_thread_list
        div(class: "flex-1 overflow-y-auto px-2 pb-3",
            data: { ai_page_target: "threadsList" }) do
          3.times do
            div(class: "mx-1 my-1.5 h-[42px] rounded-xl animate-pulse",
                style: "background:#{BORDER}")
          end
        end
      end

      def sidebar_footer
        user = current_user
        return unless user

        div(class: "flex items-center justify-between gap-2.5 px-4 py-3 flex-shrink-0",
            style: "border-top:1px solid #{BORDER}") do
          div(class: "flex items-center gap-2.5 min-w-0") do
            render UI::Avatar.new(user_initials(user), size: :sm)
            div(class: "min-w-0") do
              p(style: "font-size:12.5px;font-weight:600;color:#{INK};line-height:1.2",
                class: "truncate") { plain user.full_name }
              p(style: "font-size:11px;color:#{MUTED_TEXT};line-height:1.2;margin-top:1px",
                class: "truncate") { plain "Merchant workspace" }
            end
          end
        end
      end

      # ── Main Chat Canvas ──────────────────────────────────────────────────────

      def main_area
        div(class: "flex-1 flex flex-col min-w-0 overflow-hidden",
            style: "background:var(--page-bg)") do
          div(class: "flex-1 overflow-y-auto pt-6",
              style: "scroll-behavior:smooth",
              data: { ai_page_target: "messages" }) do
            welcome_section
          end
          input_bar
        end
      end

      def welcome_section
        pre_kyb     = !@kyb_approved && !@kyb_submitted
        in_review   = !@kyb_approved && @kyb_submitted
        headline    = pre_kyb ? "How can I help today?" : "What would you like to explore?"
        subheadline = if pre_kyb
          "Complete your KYB application to start accepting live payments."
        elsif in_review
          "Your application is submitted and under review. Typically takes 2–3 business days."
        else
          "Ask about your payment volume, channel performance, payout balances, or attach a CSV to reconcile."
        end
        suggestions = if pre_kyb
          ONBOARDING_SUGGESTIONS
        elsif in_review
          PENDING_REVIEW_SUGGESTIONS
        else
          SUGGESTIONS
        end

        div(class: "flex flex-col items-center justify-center min-h-full px-6 pb-16 pt-8",
            data: { ai_page_target: "welcome" }) do
          div(class: "max-w-[660px] w-full") do
            # Hero badge + greeting
            div(class: "flex flex-col items-center text-center mb-8") do
              div(class: "w-12 h-12 rounded-2xl flex items-center justify-center mb-4",
                  style: "background:#{CARD_BG};border:1px solid #{BORDER};" \
                         "box-shadow:0 2px 10px rgba(61,71,245,0.08);color:#3D47F5") do
                span(class: "flex w-[22px] h-[22px]") { render UI::Icon.new(:sparkles, class: "w-full h-full") }
              end

              p(style: "font-size:13.5px;font-weight:500;color:#{MUTED_TEXT};margin-bottom:4px") do
                plain "Hi #{current_user_first_name},"
              end
              h1(style: "font-family:'Plus Jakarta Sans',sans-serif;font-size:26px;font-weight:700;" \
                        "color:#{INK};letter-spacing:-0.03em;line-height:1.15;margin-bottom:8px") do
                plain headline
              end
              p(style: "font-size:13.5px;color:#{MUTED_TEXT};max-width:420px;line-height:1.5") do
                plain subheadline
              end
            end

            # Suggested prompts 2-column grid
            p(style: "font-size:10.5px;font-weight:700;text-transform:uppercase;letter-spacing:0.08em;" \
                     "color:#{SUBTLE_TEXT};margin-bottom:10px") do
              plain "Suggested prompts"
            end

            div(class: "grid grid-cols-1 md:grid-cols-2 gap-2.5 w-full text-left") do
              suggestions.each do |s|
                button(type: "button",
                       class: "ai-suggestion-chip group flex items-center justify-between gap-3 px-4 py-3.5 rounded-xl transition-all text-left cursor-pointer",
                       style: "border:1px solid #{BORDER};background:#{CARD_BG};color:#{INK}",
                       data: { action: "click->ai-page#suggest",
                               ai_page_text_param: s[:label] }) do
                  div(class: "flex items-center gap-3 min-w-0") do
                    div(class: "w-8 h-8 rounded-lg flex items-center justify-center flex-shrink-0",
                        style: "background:#{SURFACE};border:1px solid #{BORDER};color:#3D47F5") do
                      span(class: "flex w-[14px] h-[14px]") do
                        render UI::Icon.new(s[:icon], class: "w-full h-full")
                      end
                    end
                    div(class: "min-w-0") do
                      p(style: "font-size:13px;font-weight:600;color:#{INK};line-height:1.25") { plain s[:label] }
                      p(style: "font-size:11.5px;color:#{MUTED_TEXT};line-height:1.3;margin-top:2px",
                        class: "truncate") { plain s[:desc] }
                    end
                  end
                  span(class: "flex w-[13px] h-[13px] flex-shrink-0 opacity-40 group-hover:opacity-100 group-hover:translate-x-0.5 transition-all",
                       style: "color:#{MUTED_TEXT}") do
                    render UI::Icon.new(:arrow_right, class: "w-full h-full")
                  end
                end
              end
            end
          end
        end
      end

      def input_bar
        div(class: "flex-shrink-0 px-6 pb-6 pt-2",
            style: "background:var(--page-bg)") do
          div(class: "max-w-[720px] mx-auto") do
            # CSV file chip
            div(class: "hidden mb-2.5",
                data: { ai_page_target: "fileChip" }) do
              div(class: "flex items-center gap-2 px-3 py-1.5 rounded-[10px] w-fit",
                  style: "background:#{CARD_BG};border:1px solid #{BORDER_MED}") do
                span(class: "flex-shrink-0 flex w-[12px] h-[12px]",
                     style: "color:#3D47F5") { render UI::Icon.new(:paperclip, class: "w-full h-full") }
                span(class: "text-[11.5px] font-medium max-w-[260px] truncate",
                     style: "color:#{BODY_TEXT}",
                     data: { ai_page_target: "fileLabel" }) { }
                button(type: "button",
                       class: "flex-shrink-0 flex w-[12px] h-[12px] ml-1 hover:opacity-75 cursor-pointer",
                       style: "color:#{MUTED_TEXT};background:none;border:0;padding:0",
                       data: { action: "click->ai-page#removeFile" }) do
                  render UI::Icon.new(:x, class: "w-full h-full")
                end
              end
            end

            form(data: { action: "submit->ai-page#send",
                         ai_page_target: "form",
                         turbo: false }) do
              div(class: "ai-input-wrap flex flex-col rounded-2xl transition-all",
                  style: "border:1px solid #{BORDER_MED};background:#{CARD_BG};" \
                         "box-shadow:0 4px 16px rgba(0,0,0,0.04);padding:12px 14px 10px") do
                textarea(name: "message",
                         rows: 1,
                         placeholder: (if !@kyb_approved && !@kyb_submitted
                                        "Ask Yagye AI about KYB, testing payments, or going live…"
                                      elsif !@kyb_approved && @kyb_submitted
                                        "Ask about review timelines, testing, or what happens after approval…"
                                      else
                                        "Ask Yagye AI about your payments, settlements, or balances…"
                                      end),
                         class: "w-full resize-none border-0 bg-transparent text-[14px] " \
                                "leading-relaxed placeholder-gray-400 outline-none max-h-[140px]",
                         style: "color:#{INK}",
                         data: { ai_page_target: "input",
                                 action: "keydown->ai-page#keydown input->ai-page#autoResizeInput" })

                div(class: "flex items-center justify-between pt-2.5 mt-1") do
                  div(class: "flex items-center gap-1") do
                    button(type: "button",
                           class: "topbar-icon-btn inline-flex items-center gap-1.5 px-2.5 h-7 rounded-lg text-[12px] font-medium",
                           style: "color:#{MUTED_TEXT}",
                           title: "Attach CSV data",
                           data: { action: "click->ai-page#attach" }) do
                      span(class: "flex w-[13px] h-[13px]") { render UI::Icon.new(:paperclip, class: "w-full h-full") }
                      span { plain "Attach CSV" }
                    end
                  end

                  div(class: "flex items-center gap-2.5") do
                    span(style: "font-size:11px;color:#{SUBTLE_TEXT};font-weight:500") { plain "Enter ↵" }
                    button(type: "submit",
                           class: "w-8 h-8 rounded-xl flex items-center justify-center transition-all cursor-pointer " \
                                  "disabled:opacity-30 disabled:cursor-not-allowed hover:opacity-90",
                           style: "background:#3D47F5;color:#fff;border:0",
                           title: "Send message",
                           data: { ai_page_target: "submit" }) do
                      span(class: "flex w-[14px] h-[14px]") do
                        render UI::Icon.new(:arrow_up, class: "w-full h-full")
                      end
                    end
                  end
                end
              end

              input(type: "file", accept: ".csv,text/csv",
                    class: "hidden",
                    data: { ai_page_target: "fileInput",
                            action: "change->ai-page#fileChange" })
            end
          end
        end
      end

      # ── Right decorative panel ────────────────────────────────────────────────

      def right_panel
        div(class: "w-72 flex-shrink-0 flex flex-col h-full",
            style: "border-left:1px solid #{BORDER};background:#{CARD_BG}") do

          div(class: "flex-1 flex flex-col items-center justify-center px-6 pt-8 pb-4") do
            unsafe_raw(constellation_svg)
          end

          div(class: "px-6 pb-6") do
            p(style: "font-size:9.5px;font-weight:700;text-transform:uppercase;letter-spacing:0.1em;" \
                     "color:#{SUBTLE_TEXT};margin-bottom:10px") { plain "Quick actions" }

            [
              ["↵",       "Send message"],
              ["Shift ↵", "New line"],
              ["⌘ /",     "New conversation"],
              ["Esc",     "Clear input"],
              ["/csv",    "Attach CSV data"]
            ].each do |kbd, label|
              div(class: "flex items-center justify-between mb-2") do
                span(style: "font-size:12px;color:#{BODY_TEXT}") { plain label }
                span(style: "font-size:10px;font-weight:600;padding:2px 6px;border-radius:5px;" \
                            "background:#{SURFACE};border:1px solid #{BORDER_MED};color:#{MUTED_TEXT};" \
                            "font-family:ui-monospace,monospace;white-space:nowrap") { plain kbd }
              end
            end
          end

          div(style: "border-top:1px solid #{BORDER};padding:10px 20px 14px") do
            p(style: "font-size:10.5px;line-height:1.5;color:#{SUBTLE_TEXT};text-align:center") do
              plain "AI can make mistakes. Verify important information."
            end
          end
        end
      end

      def constellation_svg
        <<~SVG
          <svg viewBox="0 0 200 200" fill="none" xmlns="http://www.w3.org/2000/svg"
               style="width:180px;height:180px;overflow:visible">
            <defs>
              <radialGradient id="ybg" cx="50%" cy="50%" r="50%">
                <stop offset="0%"   stop-color="#3D47F5" stop-opacity="0.09"/>
                <stop offset="100%" stop-color="#3D47F5" stop-opacity="0"/>
              </radialGradient>
              <radialGradient id="yctr" cx="30%" cy="25%" r="70%">
                <stop offset="0%"   stop-color="#6872F8"/>
                <stop offset="100%" stop-color="#3230CC"/>
              </radialGradient>
              <filter id="yglow" x="-60%" y="-60%" width="220%" height="220%">
                <feGaussianBlur in="SourceAlpha" stdDeviation="5" result="b"/>
                <feFlood flood-color="#3D47F5" flood-opacity="0.4" result="c"/>
                <feComposite in="c" in2="b" operator="in" result="s"/>
                <feMerge><feMergeNode in="s"/><feMergeNode in="SourceGraphic"/></feMerge>
              </filter>
              <style>
                .yc-spin  { transform-box: fill-box; transform-origin: center; animation: yc-spin  90s linear infinite; }
                .yc-spin2 { transform-box: fill-box; transform-origin: center; animation: yc-spin  60s linear infinite reverse; }
                .yc-pulse { transform-box: fill-box; transform-origin: center; animation: yc-pulse  3s ease-in-out infinite; }
                .yc-pls2  { transform-box: fill-box; transform-origin: center; animation: yc-pulse  3s ease-in-out infinite 1.5s; }
                @keyframes yc-spin  { to { transform: rotate(360deg); } }
                @keyframes yc-pulse { 0%,100% { opacity:.2; } 50% { opacity:.55; } }
              </style>
            </defs>
            <circle cx="100" cy="100" r="92" fill="url(#ybg)"/>
            <circle cx="100" cy="100" r="84" stroke="rgba(61,71,245,0.13)" stroke-width="1" stroke-dasharray="5 6" class="yc-spin"/>
            <circle cx="100" cy="100" r="62" stroke="rgba(61,71,245,0.07)" stroke-width="1" stroke-dasharray="3 9" class="yc-spin2"/>
            <circle cx="100" cy="100" r="43" stroke="rgba(61,71,245,0.05)" stroke-width="1"/>
            <line x1="100" y1="100" x2="166" y2="62"  stroke="rgba(61,71,245,0.14)" stroke-width="1"/>
            <line x1="100" y1="100" x2="100" y2="16"  stroke="rgba(61,71,245,0.14)" stroke-width="1"/>
            <line x1="100" y1="100" x2="34"  y2="62"  stroke="rgba(61,71,245,0.14)" stroke-width="1"/>
            <line x1="100" y1="100" x2="34"  y2="138" stroke="rgba(61,71,245,0.14)" stroke-width="1"/>
            <line x1="100" y1="100" x2="100" y2="184" stroke="rgba(61,71,245,0.14)" stroke-width="1"/>
            <line x1="100" y1="100" x2="166" y2="138" stroke="rgba(61,71,245,0.14)" stroke-width="1"/>
            <circle r="2.2" fill="#3D47F5" opacity="0">
              <animateMotion dur="2.5s" repeatCount="indefinite" path="M100,100 L166,62"/>
              <animate attributeName="opacity" values="0;0.9;0.9;0" keyTimes="0;0.1;0.9;1" dur="2.5s" repeatCount="indefinite"/>
            </circle>
            <circle r="2.2" fill="#3D47F5" opacity="0">
              <animateMotion dur="2.9s" repeatCount="indefinite" begin="0.5s" path="M100,100 L100,16"/>
              <animate attributeName="opacity" values="0;0.9;0.9;0" keyTimes="0;0.1;0.9;1" dur="2.9s" begin="0.5s" repeatCount="indefinite"/>
            </circle>
            <circle r="2.2" fill="#3D47F5" opacity="0">
              <animateMotion dur="2.3s" repeatCount="indefinite" begin="1.1s" path="M100,100 L34,62"/>
              <animate attributeName="opacity" values="0;0.9;0.9;0" keyTimes="0;0.1;0.9;1" dur="2.3s" begin="1.1s" repeatCount="indefinite"/>
            </circle>
            <circle r="2.2" fill="#3D47F5" opacity="0">
              <animateMotion dur="2.7s" repeatCount="indefinite" begin="1.7s" path="M100,100 L34,138"/>
              <animate attributeName="opacity" values="0;0.9;0.9;0" keyTimes="0;0.1;0.9;1" dur="2.7s" begin="1.7s" repeatCount="indefinite"/>
            </circle>
            <circle r="2.2" fill="#3D47F5" opacity="0">
              <animateMotion dur="2.4s" repeatCount="indefinite" begin="0.3s" path="M100,100 L100,184"/>
              <animate attributeName="opacity" values="0;0.9;0.9;0" keyTimes="0;0.1;0.9;1" dur="2.4s" begin="0.3s" repeatCount="indefinite"/>
            </circle>
            <circle r="2.2" fill="#3D47F5" opacity="0">
              <animateMotion dur="2.6s" repeatCount="indefinite" begin="0.9s" path="M100,100 L166,138"/>
              <animate attributeName="opacity" values="0;0.9;0.9;0" keyTimes="0;0.1;0.9;1" dur="2.6s" begin="0.9s" repeatCount="indefinite"/>
            </circle>
            <circle cx="100" cy="100" r="40" fill="rgba(61,71,245,0.1)" class="yc-pulse"/>
            <circle cx="100" cy="100" r="31" fill="rgba(61,71,245,0.1)" class="yc-pls2"/>
            <circle cx="100" cy="100" r="23" fill="url(#yctr)" filter="url(#yglow)"/>
            <path d="M100 89 C100.6 95 100.6 95 100 100 C99.4 95 99.4 95 100 89 Z" fill="white" opacity="0.95"/>
            <path d="M111 100 C105 100.6 105 100.6 100 100 C105 99.4 105 99.4 111 100 Z" fill="white" opacity="0.95"/>
            <path d="M100 111 C100.6 105 100.6 105 100 100 C99.4 105 99.4 105 100 111 Z" fill="white" opacity="0.95"/>
            <path d="M89 100 C95 100.6 95 100.6 100 100 C95 99.4 95 99.4 89 100 Z"   fill="white" opacity="0.95"/>
            <circle cx="100" cy="100" r="2" fill="white"/>
            <rect x="157" y="53"  width="18" height="18" rx="5" fill="rgba(61,71,245,0.07)" stroke="rgba(61,71,245,0.28)" stroke-width="1.5"/>
            <text x="166" y="65"  text-anchor="middle" font-family="system-ui,sans-serif" font-size="6.5" font-weight="700" fill="#3D47F5" letter-spacing="-0.2">Pay</text>
            <rect x="91"  y="7"   width="18" height="18" rx="5" fill="rgba(61,71,245,0.07)" stroke="rgba(61,71,245,0.28)" stroke-width="1.5"/>
            <text x="100" y="19"  text-anchor="middle" font-family="system-ui,sans-serif" font-size="6.5" font-weight="700" fill="#3D47F5" letter-spacing="-0.2">Bal</text>
            <rect x="25"  y="53"  width="18" height="18" rx="5" fill="rgba(61,71,245,0.07)" stroke="rgba(61,71,245,0.28)" stroke-width="1.5"/>
            <text x="34"  y="65"  text-anchor="middle" font-family="system-ui,sans-serif" font-size="6.5" font-weight="700" fill="#3D47F5" letter-spacing="-0.2">Stl</text>
            <rect x="25"  y="129" width="18" height="18" rx="5" fill="rgba(61,71,245,0.07)" stroke="rgba(61,71,245,0.28)" stroke-width="1.5"/>
            <text x="34"  y="141" text-anchor="middle" font-family="system-ui,sans-serif" font-size="6.5" font-weight="700" fill="#3D47F5" letter-spacing="-0.2">Risk</text>
            <rect x="91"  y="175" width="18" height="18" rx="5" fill="rgba(61,71,245,0.07)" stroke="rgba(61,71,245,0.28)" stroke-width="1.5"/>
            <text x="100" y="187" text-anchor="middle" font-family="system-ui,sans-serif" font-size="6.5" font-weight="700" fill="#3D47F5" letter-spacing="-0.2">Anl</text>
            <rect x="157" y="129" width="18" height="18" rx="5" fill="rgba(61,71,245,0.07)" stroke="rgba(61,71,245,0.28)" stroke-width="1.5"/>
            <text x="166" y="141" text-anchor="middle" font-family="system-ui,sans-serif" font-size="6.5" font-weight="700" fill="#3D47F5" letter-spacing="-0.2">Prvd</text>
          </svg>
        SVG
      end

      def current_user_first_name
        current_user&.full_name.to_s.split.first.presence || "there"
      end

      def user_initials(user)
        user.full_name.to_s.split.map { |w| w[0] }.first(2).join.upcase.presence || "?"
      end
    end
  end
end
