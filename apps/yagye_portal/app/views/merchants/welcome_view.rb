# frozen_string_literal: true

module Merchants
  class WelcomeView < ApplicationComponent
    include UI::Theme

    def initialize(secret_key:, publishable_key:, merchant_name:, mode: "test", user_name: nil, showcase: nil, sim_msisdn: "024 100 0001")
      @secret_key      = secret_key.to_s
      @publishable_key = publishable_key.to_s
      @merchant_name   = merchant_name.to_s
      @mode            = mode.to_s.presence || "test"
      @user_name       = user_name.to_s
      @sim_msisdn      = sim_msisdn.to_s.presence || "024 100 0001"
      @showcase        = showcase || Onboarding::WelcomeShowcaseBuilder.for_merchant(
        nil,
        merchant_name: @merchant_name,
        mode:          @mode
      )
    end

    def view_template
      render Onboarding::WelcomeShell.new(
        overline: "#{mode_label} · Workspace Ready",
        title:    greeting_title,
        subtitle: "Your #{mode_noun} is active. Copy your API keys before continuing — for security, your secret key will not be shown again.",
        showcase: @showcase
      ) do
        credentials_vault
        where_to_start
        primary_cta
      end
    end

    private

    # ── Credentials Vault ───────────────────────────────────────────────────────

    def credentials_vault
      section(
        class: "wy-reveal-2",
        aria:  { label: "API credentials" },
        data:  {
          controller:                           "welcome-vault",
          "welcome-vault-payload-value":        dotenv_payload,
          "welcome-vault-filename-value":       "yagye.#{@mode}.env",
          "welcome-vault-copied-label-value":   "Copied .env"
        }
      ) do
        div(style: "border:1px solid #{BORDER_MED};border-radius:12px;background:#{CARD_BG};overflow:hidden") do
          # Header bar
          div(style: "display:flex;align-items:center;justify-content:space-between;" \
                     "padding:9.5px 15px;background:#{SURFACE};border-bottom:1px solid #{BORDER}") do
            span(style: "font-size:12px;font-weight:600;color:#{BODY_TEXT}") do
              plain "#{mode_short_label} API keys"
            end

            div(style: "display:inline-flex;align-items:center;gap:10px") do
              button(
                type:  "button",
                class: "wy-quiet-btn",
                data:  { action: "click->welcome-vault#copyPayload" }
              ) { plain "Copy .env" }

              span(style: "color:#{FAINT_TEXT};font-size:11px;user-select:none") { plain "·" }

              button(
                type:  "button",
                class: "wy-quiet-btn",
                data:  { action: "click->welcome-vault#downloadPayload" }
              ) { plain "Download .env" }
            end
          end

          # Publishable key row
          key_row(
            label:      "Publishable key",
            caption:    "Client-side · Always visible",
            warn:       false,
            value:      @publishable_key,
            masked:     false,
            border_top: false
          )

          # Secret key row
          key_row(
            label:      "Secret key",
            caption:    "Server-only · Keep secure",
            warn:       true,
            value:      @secret_key,
            masked:     true,
            border_top: true
          )
        end

        p(style: "font-size:11.5px;line-height:1.5;color:#{MUTED_TEXT};margin:9px 0 0") do
          plain "Keep your secret key out of client code and version control. If exposed, rotate it immediately in "
          a(href: developers_path,
            style: "color:#{BODY_TEXT};text-decoration:underline;text-underline-offset:2px") do
            plain "Developer Settings"
          end
          plain "."
        end
      end
    end

    def key_row(label:, caption:, warn:, value:, masked:, border_top:)
      top_rule = border_top ? "border-top:1px solid #{BORDER};" : ""
      div(style: "padding:13px 15px;#{top_rule}") do
        div(style: "display:flex;align-items:baseline;justify-content:space-between;margin-bottom:6px") do
          span(style: "font-size:12.5px;font-weight:600;color:#{INK}") { plain label }
          caption_style = warn ? "font-size:11.5px;color:#{AMBER};font-weight:500" : "font-size:11.5px;color:#{SUBTLE_TEXT}"
          span(style: caption_style) { plain caption }
        end

        div(
          style: "display:flex;align-items:center;justify-content:space-between;gap:10px;" \
                 "padding:8px 11px;background:#{SURFACE};border:1px solid #{BORDER_MED};border-radius:8px",
          data:  { controller: "key-reveal", "key-reveal-value-value": value }
        ) do
          span(
            class: "font-mono flex-1 truncate select-all",
            style: "font-size:12.5px;color:#{INK};min-width:0",
            data:  { "key-reveal-target": "display" }
          ) do
            plain masked ? mask_key(value) : value
          end

          div(style: "display:inline-flex;align-items:center;gap:10px;flex-shrink:0") do
            if masked
              button(
                type:  "button",
                class: "wy-inline-action",
                data:  { action: "click->key-reveal#toggle", "key-reveal-target": "revealBtn" }
              ) { plain "Reveal" }
            end

            button(
              type:  "button",
              class: "wy-inline-action",
              data:  { action: "click->key-reveal#copy", "key-reveal-target": "copyBtn" }
            ) do
              span(style: "width:13px;height:13px;display:flex;flex-shrink:0") do
                render UI::Icon.new(:copy, class: "w-full h-full")
              end
              span(data: { "key-reveal-target": "copyLabel" }) { plain "Copy" }
            end
          end
        end
      end
    end

    # ── Where to Start ──────────────────────────────────────────────────────────

    def where_to_start
      section(class: "wy-reveal-3", style: "margin-top:24px", aria: { label: "Next steps" }) do
        p(style: "font-size:10px;font-weight:700;text-transform:uppercase;letter-spacing:0.1em;" \
                 "color:#{SUBTLE_TEXT};margin:0 0 7px") do
          plain "Where to start"
        end

        div(style: "border-top:1px solid #{BORDER}") do
          step_row(
            num:   "01",
            title: "Make a test payment",
            href:  new_payment_link_path
          ) do
            plain "— Try simulator number "
            span(class: "font-mono", style: "font-size:11.5px;color:#{BODY_TEXT}") { plain @sim_msisdn }
          end

          step_row(
            num:   "02",
            title: "Add a webhook endpoint",
            href:  developers_path(tab: "webhooks")
          ) do
            plain "— Receive real-time "
            span(class: "font-mono", style: "font-size:11.5px;color:#{BODY_TEXT}") { plain "payment.paid" }
            plain " events"
          end

          step_row(
            num:   "03",
            title: "Complete KYB verification",
            href:  verify_step_path("profile")
          ) do
            plain "— Unlock live customer settlements"
          end
        end
      end
    end

    def step_row(num:, title:, href:, &desc_block)
      a(href: href, class: "wy-step-row") do
        span(class: "font-mono",
             style: "font-size:11px;font-weight:500;color:#{SUBTLE_TEXT};width:18px;flex-shrink:0") do
          plain num
        end

        div(style: "flex:1;min-width:0") do
          span(class: "wy-step-title") { plain title }
          span(style: "font-size:12.5px;color:#{MUTED_TEXT};margin-left:5px", &desc_block)
        end

        span(class: "wy-step-arrow") { plain "→" }
      end
    end

    # ── Primary CTA ─────────────────────────────────────────────────────────────

    def primary_cta
      div(class: "wy-reveal-4", style: "margin-top:22px") do
        form(action: welcome_confirm_path, method: "post", style: "width:100%") do
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
          button(
            type:  "submit",
            class: "w-full inline-flex items-center justify-center gap-2 hover:opacity-90 transition-opacity cursor-pointer border-0",
            style: "height:44px;border-radius:11px;background:#{BRAND};color:#ffffff;" \
                   "font-size:13.5px;font-weight:600;font-family:inherit"
          ) do
            span { plain "I've saved my keys — go to dashboard" }
            span(style: "width:14px;height:14px;display:flex;flex-shrink:0") do
              render UI::Icon.new(:arrow_right, class: "w-full h-full")
            end
          end
        end
      end
    end

    # ── Helpers ─────────────────────────────────────────────────────────────────

    def greeting_title
      name = @user_name.presence || @merchant_name.presence
      name.present? ? "Welcome, #{name}." : "Welcome aboard."
    end

    def mode_label
      case @mode
      when "live"    then "Live Mode"
      when "sandbox" then "Yagye Sandbox"
      else                "Test Mode"
      end
    end

    def mode_short_label
      case @mode
      when "live"    then "Live"
      when "sandbox" then "Sandbox"
      else                "Test"
      end
    end

    def mode_noun
      case @mode
      when "live"    then "live workspace"
      when "sandbox" then "Yagye sandbox"
      else                "sandbox"
      end
    end

    def dotenv_payload
      "YAGYE_PUBLISHABLE_KEY=#{@publishable_key}\nYAGYE_SECRET_KEY=#{@secret_key}\n"
    end

    # Yagye API keys have the prefix `<kind>_<mode>_` (e.g. `ysk_test_`, `ysk_live_`).
    # Take only the first 2 underscore-delimited segments so base64url tokens
    # (which may themselves contain `_`) are never exposed when masked.
    def mask_key(key)
      return "" if key.blank?

      parts  = key.split("_")
      prefix = parts.length >= 2 ? "#{parts.first(2).join('_')}_" : "#{key.first(4)}_"
      suffix = key.last(4)
      "#{prefix}#{"•" * 24}#{suffix}"
    end
  end
end
