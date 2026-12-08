# frozen_string_literal: true

module Dashboard
  # Rendered inside the shell's modal-frame turbo frame.
  # When the frame loads, turbo:frame-load->modal#open fires automatically,
  # giving us proper scroll-lock and panel animation for free.
  class KybModalFrameView < ApplicationComponent
    include UI::Theme

    SUGGESTIONS = [
      { icon: :arrow_right,  label: "Start now — take me through it", text: "Let's go through the verification together. Ask me each question one at a time and I'll answer." },
      { icon: :hash,         label: "What will you ask me?",          text: "What questions will you ask me during the verification process, and what information do I need ready?" },
      { icon: :layers,       label: "What do I unlock after approval?", text: "What features and capabilities unlock once my business is verified and approved?"                  },
      { icon: :clock,        label: "How long does review take?",      text: "How long does KYB review typically take after I submit my details?"                                 }
    ].freeze

    def view_template
      turbo_frame_tag("modal-frame") do
        div(class: "flex flex-col",
            style: "height:min(580px,80vh)",
            data: { controller: "ai-page", ai_page_chat_url_value: onboarding_ai_chat_path }) do
          modal_header
          messages_area
          input_bar
          modal_footer
        end
      end
    end

    private

    def modal_header
      div(class: "flex items-center justify-between px-6 py-4 flex-shrink-0",
          style: "border-bottom:1px solid #{BORDER}") do
        div(class: "flex items-center gap-3 min-w-0") do
          div(class: "w-8 h-8 rounded-xl flex items-center justify-center flex-shrink-0",
              style: "background:rgba(61,71,245,0.09)") do
            span(class: "flex w-[16px] h-[16px]", style: "color:#3D47F5") do
              render UI::Icon.new(:shield, class: "w-full h-full")
            end
          end
          div(class: "min-w-0") do
            p(style: "font-size:14px;font-weight:700;color:#{INK};letter-spacing:-0.015em") do
              plain "Your first live payment is one step away"
            end
            p(style: "font-size:11.5px;color:#{MUTED_TEXT};margin-top:1px") do
              plain "Chat with me for 5 minutes — I'll handle the verification form"
            end
          end
        end

        button(type: "button",
               class: XBTN,
               data: { action: "click->modal#close" }) do
          render UI::Icon.new(:x, class: ICON_SM)
        end
      end
    end

    def messages_area
      div(class: "flex-1 overflow-y-auto px-6 py-5",
          data: { ai_page_target: "messages" }) do
        welcome_section
      end
    end

    def welcome_section
      first_name = current_user&.full_name.to_s.split.first.presence || "there"

      div(data: { ai_page_target: "welcome" }) do
        p(style: "font-size:13.5px;color:#{MUTED_TEXT};margin-bottom:14px") do
          plain "Hi #{first_name}! Tell me about your business and I'll ask the right questions, fill in your verification form, and get you ready to accept real payments — most merchants are done in under 5 minutes."
        end

        div(class: "grid grid-cols-2 gap-2") do
          SUGGESTIONS.each do |s|
            button(type: "button",
                   class: "ai-suggestion-chip flex items-center gap-2.5 px-3.5 py-3 rounded-xl transition-all text-left cursor-pointer",
                   style: "border:1px solid #{BORDER};background:#{SURFACE}",
                   data:  { action: "click->ai-page#suggest", ai_page_text_param: s[:text] }) do
              div(class: "w-7 h-7 rounded-lg flex items-center justify-center flex-shrink-0",
                  style: "background:#{CARD_BG};border:1px solid #{BORDER};color:#3D47F5") do
                span(class: "flex w-[12px] h-[12px]") do
                  render UI::Icon.new(s[:icon], class: "w-full h-full")
                end
              end
              span(style: "font-size:12.5px;font-weight:500;color:#{INK};line-height:1.3") do
                plain s[:label]
              end
            end
          end
        end
      end
    end

    def input_bar
      div(class: "flex-shrink-0 px-5 pb-3 pt-3",
          style: "border-top:1px solid #{BORDER}") do
        form(data: { action: "submit->ai-page#send", ai_page_target: "form", turbo: false }) do
          div(class: "flex items-end gap-2 rounded-xl px-3 py-2",
              style: "border:1px solid #{BORDER_MED};background:#{CARD_BG}") do
            textarea(name: "message",
                     rows: 1,
                     placeholder: "Ask anything, or say 'let's start'…",
                     class: "flex-1 resize-none border-0 bg-transparent text-[13.5px] leading-relaxed " \
                            "placeholder-gray-400 outline-none max-h-[100px]",
                     style: "color:#{INK}",
                     data: { ai_page_target: "input",
                             action: "keydown->ai-page#keydown input->ai-page#autoResizeInput" })
            button(type: "submit",
                   class: "w-7 h-7 rounded-lg flex items-center justify-center transition-all cursor-pointer " \
                          "disabled:opacity-30 disabled:cursor-not-allowed flex-shrink-0",
                   style: "background:#3D47F5;color:#fff;border:0",
                   data:  { ai_page_target: "submit" }) do
              span(class: "flex w-[13px] h-[13px]") { render UI::Icon.new(:arrow_up, class: "w-full h-full") }
            end
          end
        end
      end
    end

    def modal_footer
      div(class: "flex-shrink-0 px-6 pb-4 pt-1 text-center") do
        a(href:  verify_path,
          class: "inline-flex items-center gap-1 text-[11.5px] no-underline hover:opacity-75 transition-opacity",
          style: "color:#{MUTED_TEXT}",
          data:  { turbo_frame: "_top" }) do
          plain "Prefer to fill the form yourself?"
          span(class: "flex w-[11px] h-[11px]") { render UI::Icon.new(:external_link, class: "w-full h-full") }
        end
      end
    end
  end
end
