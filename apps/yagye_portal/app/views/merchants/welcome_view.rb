# frozen_string_literal: true

module Merchants
  class WelcomeView < ApplicationComponent
    include UI::Theme

    def initialize(secret_key:, publishable_key:, merchant_name:, mode: "test")
      @secret_key      = secret_key
      @publishable_key = publishable_key
      @merchant_name   = merchant_name
      @mode            = mode
    end

    def view_template
      render UI::Flash.new(flash: flash)

      div(class: CANVAS_BG,
          style: "min-height:100vh;display:flex;flex-direction:column;align-items:center;" \
                 "justify-content:flex-start;padding:48px 16px 80px") do
        div(style: "width:100%;max-width:560px;display:flex;flex-direction:column;gap:24px") do
          header_section
          keys_card
          security_note
          next_steps
          footer_cta
        end
      end
    end

    private

    # ── Header ──────────────────────────────────────────────────────────────────

    def header_section
      div(style: "text-align:center;display:flex;flex-direction:column;align-items:center;gap:16px") do
        # Success icon
        div(style: "width:52px;height:52px;border-radius:50%;display:inline-flex;" \
                   "align-items:center;justify-content:center;" \
                   "background:#{TINT_GREEN};border:1.5px solid #{GREEN}33") do
          span(style: "width:24px;height:24px;color:#{GREEN};display:flex") do
            render UI::Icon.new(:check_circle, class: "w-full h-full")
          end
        end

        div do
          h1(style: "font-size:26px;font-weight:800;color:#{INK};" \
                    "letter-spacing:-0.03em;margin:0 0 8px;font-family:inherit") do
            plain "You're in."
          end

          p(style: "font-size:14px;color:#{MUTED_TEXT};line-height:1.6;margin:0") do
            if @merchant_name.present?
              plain "Welcome, #{@merchant_name}. "
            end
            plain "Your "
            strong(style: "color:#{INK};font-weight:600") { plain mode_label }
            plain " is ready. Copy your keys — the secret key won't be shown again."
          end
        end

        # Environment badge
        span(style: "display:inline-flex;align-items:center;gap:5px;padding:3px 10px;" \
                    "border-radius:999px;border:1px solid #{mode_border_color};" \
                    "background:#{mode_bg_color};font-size:11px;font-weight:700;" \
                    "color:#{mode_text_color};letter-spacing:0.06em;text-transform:uppercase") do
          span(style: "width:6px;height:6px;border-radius:50%;background:#{mode_text_color};flex-shrink:0")
          plain mode_label
        end
      end
    end

    # ── Keys card ───────────────────────────────────────────────────────────────

    def keys_card
      div(style: "background:#{CARD_BG};border:1px solid #{BORDER_MED};border-radius:16px;" \
                 "overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,0.05),0 4px 16px rgba(0,0,0,0.04)") do
        key_row(
          label:  "Publishable key",
          tag:    :always_visible,
          value:  @publishable_key,
          masked: false,
          hint:   "Safe for client-side code (checkout pages, mobile apps). Prefix: ypk_test_"
        )

        div(style: "height:1px;background:#{BORDER}")

        key_row(
          label:  "Secret key",
          tag:    :shown_once,
          value:  @secret_key,
          masked: true,
          hint:   "Server-side only — never expose in client code or commit to version control. Prefix: ysk_test_"
        )
      end
    end

    def key_row(label:, tag:, value:, masked:, hint:)
      div(style: "padding:18px 20px") do
        div(style: "display:flex;align-items:center;justify-content:space-between;margin-bottom:10px") do
          span(class: TYPE_MICRO) { plain label }
          key_tag(tag)
        end

        div(style: "display:flex;align-items:center;gap:6px;padding:10px 12px;border-radius:10px;" \
                   "background:#{SURFACE};border:1px solid #{BORDER_MED}",
            data: { controller: "key-reveal", "key-reveal-value-value": value }) do
          span(class: "#{TYPE_MONO} flex-1 truncate",
               data: { "key-reveal-target": "display" }) do
            plain masked ? mask_key(value) : value
          end

          if masked
            button(type: "button",
                   style: "flex-shrink:0;font-size:11.5px;font-weight:600;color:#{MUTED_TEXT};" \
                          "background:transparent;border:none;cursor:pointer;padding:2px 6px;" \
                          "border-radius:6px;transition:color 120ms",
                   data: { action: "click->key-reveal#toggle", "key-reveal-target": "revealBtn" }) do
              plain "Reveal"
            end
          end

          button(type: "button",
                 style: "flex-shrink:0;display:inline-flex;align-items:center;gap:4px;" \
                        "font-size:11.5px;font-weight:600;color:#{MUTED_TEXT};background:transparent;" \
                        "border:none;cursor:pointer;padding:2px 6px;border-radius:6px;" \
                        "transition:color 120ms",
                 data: { action: "click->key-reveal#copy", "key-reveal-target": "copyBtn" }) do
            span(style: "width:13px;height:13px;display:flex") do
              render UI::Icon.new(:copy, class: "w-full h-full")
            end
            span(data: { "key-reveal-target": "copyLabel" }) { plain "Copy" }
          end
        end

        p(style: "font-size:11.5px;color:#{SUBTLE_TEXT};margin:6px 0 0;line-height:1.5") do
          plain hint
        end
      end
    end

    def key_tag(type)
      case type
      when :shown_once
        span(class: "#{BADGE} #{STATUS_WARNING}") do
          span(style: "width:11px;height:11px;display:flex;margin-right:3px") do
            render UI::Icon.new(:alert_triangle, class: "w-full h-full")
          end
          plain "Shown once"
        end
      when :always_visible
        span(style: "font-size:11px;color:#{SUBTLE_TEXT};font-weight:500") { plain "Always visible" }
      end
    end

    # ── Security note ────────────────────────────────────────────────────────────

    def security_note
      div(style: "display:flex;align-items:flex-start;gap:10px;padding:12px 14px;" \
                 "background:#{TINT_AMBER};border:1px solid #{AMBER}33;border-radius:12px") do
        span(style: "width:15px;height:15px;color:#{AMBER};flex-shrink:0;margin-top:1px;display:flex") do
          render UI::Icon.new(:alert_triangle, class: "w-full h-full")
        end
        p(style: "font-size:12px;color:#{INK};line-height:1.55;margin:0") do
          strong(style: "font-weight:700") { plain "Keep your secret key private." }
          plain " Never commit it to version control, include it in client-side code, or share it. If compromised, revoke it immediately in Developer Settings."
        end
      end
    end

    # ── Next steps ───────────────────────────────────────────────────────────────

    def next_steps
      div do
        p(style: "font-size:11px;font-weight:700;color:#{MUTED_TEXT};text-transform:uppercase;" \
                 "letter-spacing:0.1em;margin:0 0 10px") { plain "What to do next" }

        div(style: "display:flex;flex-direction:column;gap:8px") do
          next_step(
            number: "1",
            title:  "Make a test payment",
            body:   "Create a payment link or use the API with a simulator MSISDN to run your first transaction.",
            href:   new_payment_link_path,
            color:  BRAND
          )
          next_step(
            number: "2",
            title:  "Add a webhook endpoint",
            body:   "Subscribe to payment events so your server receives real-time notifications.",
            href:   developers_path,
            color:  TEAL
          )
          next_step(
            number: "3",
            title:  "Complete KYB to go live",
            body:   "Test mode works immediately. Submit your business documents to unlock live payments.",
            href:   authenticated_root_path,
            color:  GREEN
          )
        end
      end
    end

    def next_step(number:, title:, body:, href:, color:)
      a(href: href,
        style: "display:flex;align-items:flex-start;gap:12px;padding:14px 16px;" \
               "background:#{CARD_BG};border:1px solid #{BORDER_MED};border-radius:12px;" \
               "text-decoration:none;transition:border-color 150ms,box-shadow 150ms") do
        # Step number badge
        span(style: "flex-shrink:0;width:22px;height:22px;border-radius:50%;" \
                    "background:#{color}18;border:1.5px solid #{color}44;" \
                    "display:flex;align-items:center;justify-content:center;" \
                    "font-size:11px;font-weight:800;color:#{color};margin-top:1px") do
          plain number
        end

        div(style: "min-width:0;flex:1") do
          div(style: "display:flex;align-items:center;justify-content:space-between;margin-bottom:3px") do
            span(style: "font-size:13px;font-weight:600;color:#{INK}") { plain title }
            span(style: "width:14px;height:14px;color:#{SUBTLE_TEXT};display:flex;flex-shrink:0") do
              render UI::Icon.new(:arrow_right, class: "w-full h-full")
            end
          end
          p(style: "font-size:12px;color:#{MUTED_TEXT};line-height:1.5;margin:0") { plain body }
        end
      end
    end

    # ── CTA ─────────────────────────────────────────────────────────────────────

    def footer_cta
      div(style: "display:flex;flex-direction:column;align-items:center;gap:12px") do
        # POST to confirm — clears session keys only after merchant explicitly continues.
        # A GET refresh of /welcome keeps the keys visible until this form is submitted.
        form(action: welcome_confirm_path, method: "post",
             style: "width:100%") do
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
          button(type: "submit",
                 class: BTN_PRIMARY,
                 style: "width:100%;justify-content:center;padding:11px 20px;" \
                        "border-radius:12px;font-size:14px;font-weight:700;cursor:pointer") do
            plain "I've saved my keys — go to dashboard"
            span(style: "width:15px;height:15px;display:flex") do
              render UI::Icon.new(:arrow_right, class: "w-full h-full")
            end
          end
        end

        p(style: "font-size:11.5px;color:#{SUBTLE_TEXT};text-align:center;margin:0") do
          plain "Need more keys later? Find them in "
          a(href: developers_path,
            style: "color:#{BRAND};text-decoration:none;font-weight:600") { plain "Developer Settings" }
          plain "."
        end
      end
    end

    # ── Helpers ─────────────────────────────────────────────────────────────────

    def mode_label
      case @mode
      when "live"    then "Live mode"
      when "sandbox" then "PSP Sandbox"
      else                "Test mode"
      end
    end

    def mode_bg_color
      @mode == "live" ? TINT_GREEN : TINT_BRAND
    end

    def mode_border_color
      @mode == "live" ? "#{GREEN}44" : "#{BRAND}44"
    end

    def mode_text_color
      @mode == "live" ? GREEN : BRAND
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
