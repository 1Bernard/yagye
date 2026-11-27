# frozen_string_literal: true

module Merchants
  class WelcomeView < ApplicationComponent
    include UI::Theme

    def initialize(secret_key:, publishable_key:, merchant_name:)
      @secret_key      = secret_key
      @publishable_key = publishable_key
      @merchant_name   = merchant_name
    end

    def view_template
      render UI::Flash.new(flash: flash)

      div class: "min-h-screen bg-gray-50 flex flex-col items-center justify-center px-4 py-16" do
        div class: "w-full max-w-[520px] flex flex-col gap-6" do
          header_section
          keys_card
          footer_cta
        end
      end
    end

    private

    def header_section
      div class: "text-center" do
        div class: "inline-flex items-center justify-center w-14 h-14 rounded-full mb-5",
            style: "background:#fef3c7" do
          span class: "w-7 h-7", style: "color:#d97706" do
            render UI::Icon.new(:check_circle, class: "w-full h-full")
          end
        end

        h1 class: "text-[28px] font-extrabold tracking-tight mb-2",
           style: "color:#{INK};font-family:'Plus Jakarta Sans',sans-serif" do
          plain "You're in."
        end

        p class: "text-[14px] text-gray-500 leading-relaxed" do
          plain "Your sandbox is live"
          plain ", #{@merchant_name}" if @merchant_name.present?
          plain ". Use the keys below to start integrating."
        end
      end
    end

    def keys_card
      div class: "bg-white rounded-2xl border border-gray-100 shadow-sm overflow-hidden" do
        key_row(
          label:  "Publishable key",
          value:  @publishable_key,
          masked: false,
          hint:   "Safe to use in client-side code — always visible in settings."
        )

        div class: "h-px bg-gray-100"

        key_row(
          label:  "Secret key",
          value:  @secret_key,
          masked: true,
          hint:   "Server-side only. This is the only time you'll see it."
        )
      end
    end

    def key_row(label:, value:, masked:, hint:)
      div class: "px-6 py-5" do
        div class: "flex items-center justify-between mb-2" do
          span class: "text-[11px] font-bold text-gray-500 uppercase tracking-[0.14em]" do
            plain label
          end

          if masked
            span class: "inline-flex items-center gap-1 text-[10px] font-semibold px-2 py-0.5 rounded-full",
                 style: "background:#fef3c7;color:#92400e" do
              span class: "w-3 h-3" do
                render UI::Icon.new(:alert_triangle, class: "w-full h-full")
              end
              plain "Shown once"
            end
          else
            span class: "text-[10px] text-gray-400 font-medium" do
              plain "Always visible"
            end
          end
        end

        div class: "flex items-center gap-2 p-3 rounded-xl bg-gray-50 border border-gray-200 font-mono text-[12px] text-gray-700",
            data: { controller: "key-reveal", "key-reveal-value-value": value } do
          span class: "flex-1 truncate",
               data: { "key-reveal-target": "display" } do
            plain masked ? mask_key(value) : value
          end

          if masked
            button(
              type:  "button",
              class: "shrink-0 text-[11px] font-semibold text-gray-500 hover:text-gray-800 transition-colors px-2",
              data:  { action: "click->key-reveal#toggle", "key-reveal-target": "revealBtn" }
            ) { plain "Reveal" }
          end

          button(
            type:  "button",
            class: "shrink-0 flex items-center gap-1 text-[11px] font-semibold text-gray-500 hover:text-amber-600 transition-colors",
            data:  { action: "click->key-reveal#copy", "key-reveal-target": "copyBtn" }
          ) do
            span class: "w-3.5 h-3.5" do
              render UI::Icon.new(:copy, class: "w-full h-full")
            end
            span(data: { "key-reveal-target": "copyLabel" }) { plain "Copy" }
          end
        end

        p class: "text-[11px] text-gray-400 mt-2 leading-relaxed" do
          plain hint
        end
      end
    end

    def footer_cta
      div class: "flex flex-col items-center gap-4" do
        a(
          href:  authenticated_root_path,
          class: "w-full inline-flex items-center justify-center gap-2 py-3.5 rounded-xl " \
                 "font-bold text-white text-sm shadow-lg hover:opacity-90 transition-opacity",
          style: "background:linear-gradient(135deg,#f59e0b 0%,#d97706 100%)"
        ) do
          plain "Go to dashboard"
          span class: "w-4 h-4" do
            render UI::Icon.new(:arrow_right, class: "w-full h-full")
          end
        end

        p class: "text-[11px] text-gray-400 text-center" do
          plain "Need more keys later? Find them in "
          a(href: developers_path, class: "text-amber-600 hover:underline font-medium") do
            plain "Developer Settings"
          end
          plain "."
        end
      end
    end

    def mask_key(key)
      return "" if key.blank?
      parts  = key.split("_")
      prefix = parts.first(3).join("_") + "_"
      suffix = key.last(4)
      "#{prefix}#{"•" * 24}#{suffix}"
    end
  end
end
