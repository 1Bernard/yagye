# frozen_string_literal: true

module Onboarding
  # Welcome & recovery-code safekeeping view for Yagye Operations (internal_staff)
  # upon completing mandatory TOTP authenticator setup. Shares Onboarding::WelcomeShell
  # and UI::Theme tokens with Merchants::WelcomeView.
  class StaffWelcomeView < ApplicationComponent
    include UI::Theme

    def initialize(current_user:, recovery_codes:, confirm_path: nil, csrf_token: nil, showcase: nil)
      @current_user   = current_user
      @recovery_codes = Array(recovery_codes)
      @confirm_path   = confirm_path
      @csrf_token     = csrf_token
      @showcase       = showcase || Onboarding::WelcomeShowcaseBuilder.for_staff(@current_user)
    end

    def view_template
      render Onboarding::WelcomeShell.new(
        overline: "Yagye Operations · Staff Access Ready",
        title:    greeting_title,
        subtitle: "Your authenticator app is verified and your internal operations profile is active. Save your backup recovery codes below — they are only shown once.",
        showcase: @showcase
      ) do
        staff_access_and_recovery_vault
        operations_queues
        primary_cta
      end
    end

    private

    # ── Staff Access & 2FA Recovery Codes Vault ─────────────────────────────────

    def staff_access_and_recovery_vault
      section(
        class: "wy-reveal-2",
        aria:  { label: "Staff credentials and recovery codes" },
        data:  {
          controller:                           "welcome-vault",
          "welcome-vault-payload-value":        recovery_file_payload,
          "welcome-vault-filename-value":       "yagye-recovery-codes.txt",
          "welcome-vault-copied-label-value":   "Copied all"
        }
      ) do
        div(style: "border:1px solid #{BORDER_MED};border-radius:12px;background:#{CARD_BG};overflow:hidden") do
          # Header bar
          div(style: "display:flex;align-items:center;justify-content:space-between;" \
                     "padding:9.5px 15px;background:#{SURFACE};border-bottom:1px solid #{BORDER}") do
            span(style: "font-size:12px;font-weight:600;color:#{BODY_TEXT}") do
              plain "Staff access & recovery codes"
            end

            div(style: "display:inline-flex;align-items:center;gap:10px") do
              button(
                type:  "button",
                class: "wy-quiet-btn",
                data:  { action: "click->welcome-vault#copyPayload" }
              ) { plain "Copy codes" }

              span(style: "color:#{FAINT_TEXT};font-size:11px;user-select:none") { plain "·" }

              button(
                type:  "button",
                class: "wy-quiet-btn",
                data:  { action: "click->welcome-vault#downloadPayload" }
              ) { plain "Download .txt" }
            end
          end

          # Assigned Internal Role row
          div(style: "padding:13px 15px") do
            div(style: "display:flex;align-items:baseline;justify-content:space-between;margin-bottom:6px") do
              span(style: "font-size:12.5px;font-weight:600;color:#{INK}") { plain "Assigned role" }
              span(style: "font-size:11.5px;color:#{SUBTLE_TEXT}") { plain "TOTP enforced · #{idle_timeout_minutes}m idle timeout" }
            end

            div(style: "display:flex;align-items:center;justify-content:space-between;gap:10px;" \
                       "padding:8px 11px;background:#{SURFACE};border:1px solid #{BORDER_MED};border-radius:8px") do
              div(class: "truncate", style: "min-width:0") do
                span(style: "font-size:12.5px;font-weight:600;color:#{INK}") { plain primary_role_name }
                span(style: "font-size:12px;color:#{MUTED_TEXT};margin-left:6px") do
                  plain "· Internal · All modes & merchants"
                end
              end

              span(class: "tabular-nums", style: "font-size:11.5px;color:#{MUTED_TEXT};white-space:nowrap;flex-shrink:0") do
                plain "#{granted_permission_count} permissions"
              end
            end
          end

          # Single-use 2FA Recovery Codes row
          div(style: "padding:13px 15px;border-top:1px solid #{BORDER}") do
            div(style: "display:flex;align-items:baseline;justify-content:space-between;margin-bottom:6px") do
              span(style: "font-size:12.5px;font-weight:600;color:#{INK}") { plain "2FA recovery codes" }
              span(style: "font-size:11.5px;color:#{AMBER};font-weight:500") { plain "Single-use · Shown once" }
            end

            grid_cols = (@recovery_codes.size % 5).zero? ? "grid-cols-2 sm:grid-cols-5" : "grid-cols-2 sm:grid-cols-4"
            font_sz   = (@recovery_codes.size % 5).zero? ? "font-size:10px;letter-spacing:0.01em" : "font-size:11px;letter-spacing:0.03em"

            div(class: "grid #{grid_cols} gap-1.5 font-mono") do
              @recovery_codes.each do |code|
                button(
                  type:  "button",
                  class: "wy-recovery-cell",
                  style: font_sz,
                  title: "Click to copy code",
                  data:  {
                    action: "click->welcome-vault#copyCell",
                    code:   code
                  }
                ) { plain code }
              end
            end
          end
        end

        p(style: "font-size:11.5px;line-height:1.5;color:#{MUTED_TEXT};margin:9px 0 0") do
          plain "Store these codes in 1Password or a secure vault. Dual-control approvals (SoD) and merchant support views are recorded in "
          a(href: activity_path,
            style: "color:#{BODY_TEXT};text-decoration:underline;text-underline-offset:2px") do
            plain "Audit Activity"
          end
          plain "."
        end
      end
    end

    # ── Operations Queues ───────────────────────────────────────────────────────

    def operations_queues
      section(class: "wy-reveal-3", style: "margin-top:24px", aria: { label: "Operations queues" }) do
        p(style: "font-size:10px;font-weight:700;text-transform:uppercase;letter-spacing:0.1em;" \
                 "color:#{SUBTLE_TEXT};margin:0 0 7px") do
          plain "Operations queues"
        end

        div(style: "border-top:1px solid #{BORDER}") do
          queue_row(
            num:   "01",
            title: "KYB & compliance queue",
            desc:  "— Verify UBOs, AML hits & live grants",
            href:  kyb_reviews_path
          )

          queue_row(
            num:   "02",
            title: "Settlements & reserves",
            desc:  "— Dual-control batch & payout sign-off",
            href:  settlement_batches_path
          )

          queue_row(
            num:   "03",
            title: "Smart routing & rail health",
            desc:  "— Live throughput across MoMo & cards",
            href:  developers_providers_path
          )
        end
      end
    end

    def queue_row(num:, title:, desc:, href:)
      a(href: href, class: "wy-step-row") do
        span(class: "font-mono",
             style: "font-size:11px;font-weight:500;color:#{SUBTLE_TEXT};width:18px;flex-shrink:0") do
          plain num
        end

        div(style: "flex:1;min-width:0") do
          span(class: "wy-step-title") { plain title }
          span(style: "font-size:12.5px;color:#{MUTED_TEXT};margin-left:5px") { plain desc }
        end

        span(class: "wy-step-arrow") { plain "→" }
      end
    end

    # ── Primary CTA ─────────────────────────────────────────────────────────────

    def primary_cta
      target_action = @confirm_path.presence || welcome_confirm_path
      token_val     = @csrf_token.presence || form_authenticity_token

      div(class: "wy-reveal-4", style: "margin-top:22px") do
        form(action: target_action, method: "post", style: "width:100%") do
          input(type: "hidden", name: "authenticity_token", value: token_val)
          button(
            type:  "submit",
            class: "w-full inline-flex items-center justify-center gap-2 hover:opacity-90 transition-opacity cursor-pointer border-0",
            style: "height:44px;border-radius:11px;background:#{BRAND};color:#ffffff;" \
                   "font-size:13.5px;font-weight:600;font-family:inherit"
          ) do
            span { plain "I've saved my recovery codes — go to dashboard" }
            span(style: "width:14px;height:14px;display:flex;flex-shrink:0") do
              render UI::Icon.new(:arrow_right, class: "w-full h-full")
            end
          end
        end
      end
    end

    # ── Helpers ─────────────────────────────────────────────────────────────────

    def greeting_title
      name = @current_user&.full_name.to_s.strip
      name.present? ? "Welcome, #{name}." : "Welcome to Operations."
    end

    def primary_role_name
      roles = @current_user ? @current_user.roles.to_a : []
      roles.map(&:name).join(", ").presence || "Internal Staff"
    end

    def granted_permission_count
      return 0 unless @current_user

      @current_user.active_user_roles
        .joins(role: :role_permissions)
        .distinct
        .count("role_permissions.permission_key")
    rescue StandardError
      0
    end

    def idle_timeout_minutes
      ((@current_user&.timeout_in || 15.minutes).to_i / 60).clamp(1, 120)
    end

    def recovery_file_payload
      email = @current_user&.email.to_s
      lines = [
        "Yagye Operations — 2FA Backup Recovery Codes",
        "Account: #{email} (#{primary_role_name})",
        "Generated: #{Time.current.strftime('%Y-%m-%d')}",
        "",
        "Keep these codes safe. Each code can only be used once:",
        ""
      ]
      @recovery_codes.each_with_index { |c, idx| lines << "#{idx + 1}. #{c}" }
      "#{lines.join("\n")}\n"
    end
  end
end
