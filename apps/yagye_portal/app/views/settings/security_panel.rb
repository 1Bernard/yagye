# frozen_string_literal: true

module Settings
  class SecurityPanel < ApplicationComponent
    include UI::Theme

    def initialize(current_user:, audit_events: [], active_sessions: [], current_session_digest: nil, password_error: nil, password_error_field: nil)
      @current_user          = current_user
      @audit_events          = audit_events
      @active_sessions       = active_sessions
      @current_session_digest = current_session_digest
      @password_error        = password_error
      @password_error_field  = password_error_field
    end

    def view_template
      totp_on    = @current_user&.otp_required_for_login
      has_passkey = @current_user&.passkey_credentials&.any?
      score      = if totp_on && has_passkey then 100
      elsif totp_on             then 85
      else                           50
      end
      div(class: "flex flex-col gap-5") do
        security_health_card(score, totp_on)
        authentication_card(totp_on)
        sessions_card
        render Settings::PasskeysSection.new(current_user: @current_user)
      end
    end

    private

    # ── Security health ───────────────────────────────────────────────────────

    def security_health_card(score, totp_on)
      color  = score >= 80 ? GREEN : AMBER
      bg     = score >= 80 ? "rgba(22,163,74,0.07)" : "rgba(217,119,6,0.07)"
      border = score >= 80 ? "rgba(22,163,74,0.28)" : "rgba(217,119,6,0.28)"

      div(class: "rounded-2xl px-6 py-5 flex items-center gap-5",
          style: "background:#{bg};border:1px solid #{border}") do
        score_ring(score, color)
        div(class: "flex-1 min-w-0") do
          p(class: "text-[15px] font-bold text-gray-900") do
            plain "Account security is #{score}%"
          end
          p(class: "#{TYPE_CAPTION} mt-0.5 mb-3") do
            plain(totp_on ? "Your account is well protected. Keep your 2FA recovery codes safe." :
                            "Enable two-factor authentication to strengthen your account.")
          end
          div(class: "h-[5px] rounded-full overflow-hidden", style: "background:rgba(128,128,128,0.18)") do
            div(class: "h-full rounded-full",
                style: "width:#{score}%;background:#{color};transition:width 600ms ease")
          end
        end
        unless totp_on
          render UI::Button.new(variant: :primary, href: settings_totp_new_path) do
            render UI::Icon.new(:shield, class: ICON_SM)
            plain "Enable 2FA"
          end
        end
      end
    end

    def score_ring(score, color)
      deg = (score * 3.6).round(1)
      div(class: "w-[56px] h-[56px] rounded-full flex-shrink-0 flex items-center justify-center p-[5px]",
          style: "background:conic-gradient(#{color} #{deg}deg, rgba(128,128,128,0.18) #{deg}deg)") do
        div(class: "w-full h-full rounded-full bg-white flex items-center justify-center") do
          span(class: "text-[11px] font-bold leading-none", style: "color:#{color}") { plain "#{score}%" }
        end
      end
    end

    # ── Authentication ────────────────────────────────────────────────────────

    def authentication_card(totp_on)
      div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
        div(class: "px-6 py-5 border-b border-gray-100") do
          p(class: TYPE_TITLE) { plain "Authentication" }
          p(class: "#{TYPE_CAPTION} mt-[3px]") { plain "Manage how you verify your identity when signing in." }
        end

        # Password section
        div(class: "px-6 pt-5 pb-5 border-b border-gray-100",
            data: { controller: "inline-edit" }) do
          p(class: "text-[10.5px] font-semibold text-gray-400 uppercase tracking-widest mb-4") { plain "Password" }
          has_password = @current_user&.provider.blank? || @current_user&.password_set_by_user?

          # ── Display state ────────────────────────────────────────────────
          div(class: "flex items-center gap-4",
              hidden: @password_error.present?,
              data: { inline_edit_target: "display" }) do
            div(class: "flex-1") do
              if has_password
                div(class: "flex items-center gap-3 mb-1") do
                  div(class: "flex items-center gap-[4px]") do
                    10.times { span(class: "inline-block w-[6px] h-[6px] rounded-full bg-gray-300 flex-shrink-0") }
                  end
                  span(class: "#{BADGE} #{STATUS_SUCCESS} inline-flex items-center gap-[5px] flex-shrink-0") do
                    span(class: "w-[5px] h-[5px] rounded-full bg-green-600 flex-shrink-0")
                    plain "Password set"
                  end
                end
                p(class: TYPE_CAPTION) do
                  plain "Last updated #{fmt_date(@current_user.updated_at)}. Use Change to update it."
                end
              else
                div(class: "flex items-center gap-[7px] mb-1") do
                  span(class: "#{BADGE} #{STATUS_WARNING} inline-flex items-center gap-[5px] flex-shrink-0") do
                    span(class: "w-[5px] h-[5px] rounded-full bg-amber-500 flex-shrink-0")
                    plain "No password"
                  end
                end
                p(class: TYPE_CAPTION) do
                  plain "You signed in with #{@current_user&.provider&.humanize || 'a social account'}. Set a password to also sign in with email."
                end
              end
            end
            div(data: { inline_edit_target: "trigger" }) do
              render UI::Button.new(variant: :secondary,
                     data: { action: "click->inline-edit#edit" }) do
                render UI::Icon.new(:edit, class: ICON_SM)
                plain(has_password ? "Change" : "Set password")
              end
            end
          end

          # ── Edit state (hidden unless there's a password error) ──────────
          div(hidden: @password_error.blank?, data: { inline_edit_target: "form" }) do
            form(action: settings_password_path, method: "post",
                 class: "flex flex-col gap-3 pt-1",
                 data: { controller: "password-strength" }) do
              input(type: "hidden", name: "_method",            value: "patch")
              input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
              if has_password
                render UI::InputField.new(name: "current_password", label: "Current password",
                                          type: "password", autocomplete: "current-password",
                                          toggle_visibility: true,
                                          error: (@password_error if @password_error_field == :current))
              end
              render UI::InputField.new(name: "password", label: "New password",
                                        type: "password", autocomplete: "new-password",
                                        toggle_visibility: true,
                                        data: { password_strength_target: "password",
                                                action: "input->password-strength#check" })
              password_checklist
              render UI::InputField.new(name: "password_confirmation", label: "Confirm new password",
                                        type: "password", autocomplete: "new-password",
                                        toggle_visibility: true,
                                        error: (@password_error if @password_error_field == :confirmation))
              div(class: "flex items-center gap-3 pt-1") do
                render UI::Button.new(variant: :primary, type: "submit", disabled: true,
                                      data: { password_strength_target: "submit" }) do
                  render UI::Icon.new(:shield, class: ICON_SM)
                  plain(has_password ? "Update password" : "Set password")
                end
                button(type: "button",
                       class: "text-[12.5px] font-medium text-gray-400 hover:text-gray-700 transition-colors bg-transparent border-0 cursor-pointer p-0",
                       data: { action: "click->inline-edit#cancel" }) do
                  plain "Cancel"
                end
              end
            end
          end
        end

        # 2FA section
        div(class: "px-6 pt-5 pb-5") do
          p(class: "text-[10.5px] font-semibold text-gray-400 uppercase tracking-widest mb-4") { plain "Two-step verification" }
          div(class: "flex flex-col gap-[10px]") do
            totp_method_row(totp_on)
            auth_method_row("SMS / phone number", :phone,
                            desc: "Receive a one-time code via text message", coming_soon: true)
            email_otp_row(totp_on)
          end
        end
      end
    end

    def password_checklist
      div(class: "flex flex-col gap-[7px] px-[2px]") do
        rule_item("minLength", "At least 12 characters")
        rule_item("uppercase", "One uppercase letter")
        rule_item("number",    "One number")
        rule_item("special",   "One special character")
      end
    end

    def rule_item(key, label)
      div(class: "flex items-center gap-[7px] text-gray-400 transition-colors duration-150",
          data: { password_strength_target: "rule", rule: key }) do
        span(class: "block w-[13px] h-[13px] rounded-full border-[1.5px] border-current flex-shrink-0",
             data: { role: "unmet" })
        span(hidden: true, class: "flex-shrink-0", data: { role: "met" }) do
          render UI::Icon.new(:check_circle, class: "w-[13px] h-[13px]")
        end
        span(class: "text-[12px]") { plain label }
      end
    end

    def totp_method_row(enabled)
      if enabled
        div(data: { controller: "inline-edit" }) do
          div(class: "flex items-center gap-3", data: { inline_edit_target: "display" }) do
            totp_icon_box
            div(class: "flex-1 min-w-0") do
              span(class: TYPE_BODY_MD) { plain "Authenticator app (TOTP)" }
              p(class: TYPE_CAPTION) { plain "Google Authenticator, Authy, 1Password" }
            end
            div(data: { inline_edit_target: "trigger" }) do
              render UI::Button.new(variant: :danger,
                                    data: { action: "click->inline-edit#edit" }) do
                render UI::Icon.new(:shield_off, class: ICON_SM)
                plain "Disable"
              end
            end
          end

          div(hidden: true, data: { inline_edit_target: "form" }) do
            totp_disable_form
          end
        end
      else
        div(class: "flex items-center gap-3") do
          totp_icon_box
          div(class: "flex-1 min-w-0") do
            span(class: TYPE_BODY_MD) { plain "Authenticator app (TOTP)" }
            p(class: TYPE_CAPTION) { plain "Google Authenticator, Authy, 1Password" }
          end
          render UI::Button.new(variant: :secondary, href: settings_totp_new_path) do
            render UI::Icon.new(:shield, class: ICON_SM)
            plain "Enable"
          end
        end
      end
    end

    def totp_icon_box
      div(class: "w-8 h-8 rounded-xl bg-gray-100 border border-gray-200 flex items-center justify-center flex-shrink-0") do
        span(class: "flex w-[14px] h-[14px] text-gray-400") do
          render UI::Icon.new(:shield, class: "w-full h-full")
        end
      end
    end

    def totp_disable_form
      form(action: settings_totp_delete_path, method: "post",
           class: "flex flex-col gap-3 pt-1") do
        input(type: "hidden", name: "_method",            value: "delete")
        input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)

        div(class: "flex items-start gap-2 px-4 py-3 bg-amber-50 border border-amber-200 rounded-xl") do
          span(class: "flex-shrink-0 w-4 h-4 mt-px text-amber-600") do
            render UI::Icon.new(:alert_circle, class: "w-full h-full")
          end
          p(class: "text-[12.5px] text-amber-800") do
            plain "Removing 2FA makes your account less secure. You'll only be protected by your email and password."
          end
        end

        render UI::InputField.new(name: "current_password", label: "Current password",
                                   type: "password", autocomplete: "current-password")

        div(class: "flex items-center gap-3 pt-1") do
          render UI::Button.new(variant: :danger, type: "submit") do
            render UI::Icon.new(:shield_off, class: ICON_SM)
            plain "Disable 2FA"
          end
          button(type: "button",
                 class: "text-[12.5px] font-medium text-gray-400 hover:text-gray-700 transition-colors bg-transparent border-0 cursor-pointer p-0",
                 data: { action: "click->inline-edit#cancel" }) { plain "Cancel" }
        end
      end
    end

    def email_otp_row(totp_on)
      # When TOTP is off, email OTP is the only second factor — lock it on.
      # When TOTP is on, the user can choose to disable the email backup.
      checked  = true
      locked   = !totp_on

      auth_method_row(
        "Email one-time code", :mail,
        desc:    totp_on ? "Used as a fallback if you don't have your authenticator app." \
                         : "A code will be sent to your email each time you sign in.",
        checked: checked,
        disabled: locked,
        title:    locked ? "Enable an authenticator app before disabling email codes." : nil
      )
    end

    def auth_method_row(label, icon, desc: nil, checked: false, coming_soon: false, toggle_href: nil, **toggle_attrs)
      div(class: "flex items-center gap-3 #{coming_soon ? 'opacity-50' : ''}") do
        div(class: "w-8 h-8 rounded-xl bg-gray-100 border border-gray-200 flex items-center justify-center flex-shrink-0") do
          span(class: "flex w-[14px] h-[14px] text-gray-400") do
            render UI::Icon.new(icon, class: "w-full h-full")
          end
        end
        div(class: "flex-1 min-w-0") do
          div(class: "flex items-center gap-2") do
            span(class: TYPE_BODY_MD) { plain label }
            if coming_soon
              span(class: "#{BADGE} #{STATUS_NEUTRAL}") { plain "Coming soon" }
            end
          end
          p(class: TYPE_CAPTION) { plain desc } if desc
        end
        render UI::Toggle.new(name: "auth_#{label.downcase.gsub(/\W+/, '_')}", checked: checked,
                              href: toggle_href, **toggle_attrs)
      end
    end

    # ── Sessions ──────────────────────────────────────────────────────────────

    def sessions_card
      sessions = @active_sessions.presence || []
      other_sessions = sessions.reject { |s| s.session_token_digest == @current_session_digest }

      div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
        div(class: "px-6 py-5 border-b border-gray-100 flex items-center justify-between") do
          div do
            p(class: TYPE_TITLE) { plain "Browsers & devices" }
            p(class: "#{TYPE_CAPTION} mt-[3px]") do
              plain "Active sessions on your account. Remove any you don't recognise."
            end
          end
          if other_sessions.any?
            form(action: settings_revoke_all_sessions_path, method: "post",
                 data: { turbo_method: "delete", turbo_confirm: "Sign out all other sessions?" }) do
              input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
              render UI::Button.new(variant: :danger, type: "submit") do
                render UI::Icon.new(:logout, class: ICON_SM)
                plain "Sign out others"
              end
            end
          end
        end

        if sessions.empty?
          session_row(label: "Current session",
                      sub: "This device · #{fmt_date(Time.current)}",
                      current: true,
                      session: nil)
        else
          sessions.first(8).each do |s|
            is_current = s.session_token_digest == @current_session_digest
            session_row(
              label:   s.ip.presence || "Unknown device",
              sub:     "Last active #{fmt_datetime(s.created_at)}",
              current: is_current,
              session: s
            )
          end
        end
      end
    end

    def session_row(label:, sub:, current: false, session: nil)
      div(class: "group flex items-center gap-4 px-6 py-[14px] border-b border-gray-50 last:border-0 hover:bg-gray-50/60 transition-colors") do
        div(class: "w-9 h-9 rounded-xl bg-gray-100 border border-gray-200 flex items-center justify-center flex-shrink-0") do
          span(class: "flex w-[15px] h-[15px] text-gray-400") do
            render UI::Icon.new(:globe, class: "w-full h-full")
          end
        end
        div(class: "flex-1 min-w-0") do
          p(class: TYPE_BODY_MD) { plain label }
          p(class: TYPE_CAPTION) { plain sub }
        end
        if current
          span(class: "#{BADGE} #{STATUS_SUCCESS} flex-shrink-0") { plain "Current session" }
        elsif session
          form(action: settings_revoke_session_path(SecureId.encode(session)), method: "post",
               data: { turbo_method: "delete" }) do
            input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
            button(type: "submit",
                   class: "flex w-7 h-7 rounded-lg items-center justify-center text-gray-300 " \
                          "hover:text-red-500 hover:bg-red-50 transition-colors border-0 bg-transparent " \
                          "cursor-pointer ml-1 opacity-0 group-hover:opacity-100") do
              span(class: "flex w-[14px] h-[14px]") { render UI::Icon.new(:x, class: "w-full h-full") }
            end
          end
        end
      end
    end
  end
end
