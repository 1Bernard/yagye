# frozen_string_literal: true

module Onboarding
  # Full-page conversational KYB onboarding view.
  # Reuses the ai-page Stimulus controller (same as Ai::MerchantChat::IndexView)
  # but wires it to /onboarding/ai-assist and shows KYB step progress in the
  # sidebar instead of generic thread history only.
  class AiChatView < ApplicationComponent
    include UI::Theme

    SUGGESTIONS = [
      { icon: :building,     label: "Tell me about your business",    desc: "Business type, what you do, and registration" },
      { icon: :shield,       label: "What's my KYB status?",          desc: "See which steps are done and what's next"      },
      { icon: :check_circle, label: "What documents do I need?",      desc: "Required certificates and IDs for approval"    },
      { icon: :clock,        label: "How long does review take?",     desc: "Typical KYB turnaround and what to expect"     },
      { icon: :layers,       label: "What unlocks after KYB?",        desc: "PSP Providers, routing, and live payments"     },
      { icon: :arrow_right,  label: "I'm ready — what do I do next?", desc: "Next step to complete your application"        }
    ].freeze

    STEP_ICONS = {
      "profile"    => :building,
      "contact"    => :mail,
      "settlement" => :bank,
      "documents"  => :file,
      "agreement"  => :check
    }.freeze

    def initialize(kyb: nil)
      @kyb = kyb
    end

    def view_template
      render Layout::Shell.new(
        active_nav:      :verify,
        title:           "Verify Your Business",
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
                  ai_page_chat_url_value: onboarding_ai_chat_path }) do
        left_sidebar
        main_area
      end
    end

    # ── Left Sidebar ─────────────────────────────────────────────────────────

    def left_sidebar
      div(class: "w-[264px] flex-shrink-0 flex flex-col h-full",
          style: "background:#{CARD_BG};border-right:1px solid #{BORDER}") do
        sidebar_header
        kyb_progress_panel
        sidebar_section_label("Past conversations")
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
            span(class: "flex w-[14px] h-[14px]") { render UI::Icon.new(:shield, class: "w-full h-full") }
          end
          span(style: "font-size:14px;font-weight:700;color:#{INK};letter-spacing:-0.015em") do
            plain "Verify Business"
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

    def kyb_progress_panel
      return unless @kyb

      div(class: "px-3 py-3",
          style: "border-bottom:1px solid #{BORDER}") do
        p(style: "font-size:10px;font-weight:700;text-transform:uppercase;letter-spacing:0.08em;" \
                 "color:#{SUBTLE_TEXT};margin-bottom:8px;padding:0 4px") do
          plain "Verification steps"
        end

        @kyb.steps.each do |step|
          step_row(step)
        end

        # Overall progress bar
        div(class: "mt-3 px-1") do
          div(class: "flex items-center justify-between mb-1") do
            span(style: "font-size:11px;color:#{MUTED_TEXT}") { plain "#{@kyb.completed_count} of #{@kyb.total_count} steps" }
            span(style: "font-size:11px;font-weight:600;color:#3D47F5") { plain "#{@kyb.percent}%" }
          end
          div(class: "h-1 w-full rounded-full", style: "background:#{BORDER}") do
            div(class: "h-1 rounded-full transition-all",
                style: "width:#{@kyb.percent}%;background:#3D47F5")
          end
        end
      end
    end

    def step_row(step)
      icon  = STEP_ICONS.fetch(step.key, :check_circle)
      color = step.complete ? "#10b981" : "#9ca3af"
      bg    = step.complete ? "rgba(16,185,129,0.08)" : SURFACE

      div(class: "flex items-center gap-2.5 px-2 py-2 rounded-lg mb-1",
          style: "background:#{bg}") do
        div(class: "w-6 h-6 rounded-md flex items-center justify-center flex-shrink-0",
            style: "background:#{step.complete ? 'rgba(16,185,129,0.12)' : BORDER};color:#{color}") do
          span(class: "flex w-[11px] h-[11px]") do
            render UI::Icon.new(step.complete ? :check : icon, class: "w-full h-full")
          end
        end
        span(style: "font-size:12px;font-weight:#{step.complete ? '500' : '400'};color:#{step.complete ? '#10b981' : BODY_TEXT}") do
          plain step.label
        end
      end
    end

    def sidebar_section_label(text)
      div(class: "px-4 pt-3 pb-1.5") do
        p(style: "font-size:10px;font-weight:700;text-transform:uppercase;letter-spacing:0.08em;color:#{SUBTLE_TEXT}") do
          plain text
        end
      end
    end

    def sidebar_thread_list
      div(class: "flex-1 overflow-y-auto px-2 pb-3",
          data: { ai_page_target: "threadsList" }) do
        div(class: "mx-1 my-1 h-[38px] rounded-xl animate-pulse", style: "background:#{BORDER}")
      end
    end

    def sidebar_footer
      div(class: "flex flex-col gap-2 px-4 py-3 flex-shrink-0",
          style: "border-top:1px solid #{BORDER}") do
        a(href: verify_path,
          class: "flex items-center justify-center gap-1.5 w-full px-3 py-2 rounded-xl " \
                 "text-[12px] font-medium no-underline transition-opacity hover:opacity-80",
          style: "background:#{SURFACE};color:#{BODY_TEXT};border:1px solid #{BORDER}",
          data: { turbo_frame: "_top" }) do
          span(class: "flex w-[12px] h-[12px]", style: "color:#{MUTED_TEXT}") do
            render UI::Icon.new(:external_link, class: "w-full h-full")
          end
          plain "Open step-by-step form"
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
      first_name = current_user&.full_name.to_s.split.first.presence || "there"

      div(class: "flex flex-col items-center justify-center min-h-full px-6 pb-16 pt-8",
          data: { ai_page_target: "welcome" }) do
        div(class: "max-w-[660px] w-full") do
          div(class: "flex flex-col items-center text-center mb-8") do
            div(class: "w-12 h-12 rounded-2xl flex items-center justify-center mb-4",
                style: "background:#{CARD_BG};border:1px solid #{BORDER};" \
                       "box-shadow:0 2px 10px rgba(61,71,245,0.08);color:#3D47F5") do
              span(class: "flex w-[22px] h-[22px]") { render UI::Icon.new(:shield, class: "w-full h-full") }
            end

            p(style: "font-size:13.5px;font-weight:500;color:#{MUTED_TEXT};margin-bottom:4px") do
              plain "Welcome, #{first_name}"
            end
            h1(style: "font-family:'Plus Jakarta Sans',sans-serif;font-size:26px;font-weight:700;" \
                      "color:#{INK};letter-spacing:-0.03em;line-height:1.15;margin-bottom:8px") do
              plain "Let's get you verified"
            end
            p(style: "font-size:13.5px;color:#{MUTED_TEXT};max-width:440px;line-height:1.5") do
              plain "Tell me about your business and I'll help you complete your verification. " \
                    "Once approved, you'll be ready to accept live payments."
            end
          end

          p(style: "font-size:10.5px;font-weight:700;text-transform:uppercase;letter-spacing:0.08em;" \
                   "color:#{SUBTLE_TEXT};margin-bottom:10px") do
            plain "Where would you like to start?"
          end

          div(class: "grid grid-cols-1 md:grid-cols-2 gap-2.5 w-full text-left") do
            SUGGESTIONS.each do |s|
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
          form(data: { action: "submit->ai-page#send",
                       ai_page_target: "form",
                       turbo: false }) do
            div(class: "ai-input-wrap flex flex-col rounded-2xl transition-all",
                style: "border:1px solid #{BORDER_MED};background:#{CARD_BG};" \
                       "box-shadow:0 4px 16px rgba(0,0,0,0.04);padding:12px 14px 10px") do
              textarea(name: "message",
                       rows: 1,
                       placeholder: "Tell me about your business or ask anything about verification…",
                       class: "w-full resize-none border-0 bg-transparent text-[14px] " \
                              "leading-relaxed placeholder-gray-400 outline-none max-h-[140px]",
                       style: "color:#{INK}",
                       data: { ai_page_target: "input",
                               action: "keydown->ai-page#keydown input->ai-page#autoResizeInput" })

              div(class: "flex items-center justify-end pt-2.5 mt-1 gap-2.5") do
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
        end
      end
    end
  end
end
