# frozen_string_literal: true

module Auth
  class SignInView < ApplicationComponent
    include UI::Theme

    def initialize(resource:, csrf_token:)
      @resource   = resource
      @csrf_token = csrf_token
    end

    def view_template
      render Auth::Shell.new(
        title: "The simplest way to pay across Africa",
        subtitle: "Enter your credentials to access your account"
      ) do
        render UI::ErrorSummary.new(errors: @resource.errors)

        div(data: {
          controller:                    "sso-domain",
          sso_domain_check_url_value:    sso_check_path,
          sso_domain_initiate_url_value: sso_initiate_path
        }) do
        form action: user_session_path, method: :post, class: "space-y-5" do
          input type: :hidden, name: "authenticity_token", value: @csrf_token

          # ── Email ──────────────────────────────────────────────────────────
          render UI::InputField.new(
            name:         "user[email]",
            id:           "user_email",
            label:        "Email address",
            type:         "email",
            value:        @resource.email.to_s,
            icon:         :mail,
            autocomplete: "email",
            autofocus:    true,
            required:     true,
            placeholder:  "you@company.com",
            data:         { action: "blur->sso-domain#check", sso_domain_target: "email" }
          )

          # ── Password ───────────────────────────────────────────────────────
          div do
            div(class: "flex items-center justify-between mb-1.5") do
              label(for: "user_password", class: TEXT_LABEL) { plain "Password" }
              a(href: new_user_password_path,
                class: "text-[11px] font-semibold text-blue-600 hover:text-blue-700 transition-colors") do
                plain "Forgot password?"
              end
            end
            render UI::InputField.new(
              name:             "user[password]",
              id:               "user_password",
              label:            "Password",
              type:             "password",
              icon:             :lock,
              toggle_visibility: true,
              suppress_label:   true,
              autocomplete:     "current-password",
              required:         true,
              placeholder:      "••••••••"
            )
          end

          # ── Remember me ────────────────────────────────────────────────────
          label class: "flex items-center gap-2.5 cursor-pointer" do
            input(
              type: :checkbox,
              name: "user[remember_me]",
              value: "1",
              class: UI::Theme::CHECKBOX
            )
            span class: "text-[12.5px] text-gray-600 select-none" do
              plain "Stay signed in for 30 days"
            end
          end

          # ── Submit + trust signal ──────────────────────────────────────────
          div do
            button(
              type: :submit,
              class: "w-full inline-flex items-center justify-center rounded-xl px-4 py-3.5 " \
                     "text-sm font-semibold text-white transition-opacity hover:opacity-90 shadow-lg",
              style: "background-color: #3D47F5",
              data: {
                controller: "loading-button",
                action: "click->loading-button#start",
                loading_button_loading_text_value: "Signing in…"
              }
            ) do
              render UI::Icon.new(:spinner, class: "w-4 h-4 mr-2 animate-spin hidden",
                                            data: { loading_button_target: "spinner" })
              span(data: { loading_button_target: "label" }) { plain "Sign in" }
              render UI::Icon.new(:arrow_right, class: "w-4 h-4 ml-1")
            end

            div class: "flex items-center justify-center gap-1.5 mt-3.5 text-gray-500" do
              render UI::Icon.new(:shield, class: "w-3.5 h-3.5")
              span class: "text-[11px]" do
                plain "Secured with 256-bit TLS encryption"
              end
            end
          end

          # ── Passkey alternative ────────────────────────────────────────────
          div(class: "flex items-center gap-3") do
            div(class: "flex-1 h-px bg-gray-200")
            span(class: "text-[11px] text-gray-400 font-medium flex-shrink-0") { plain "or" }
            div(class: "flex-1 h-px bg-gray-200")
          end

          div(
            data: {
              controller: "passkey-auth",
              passkey_auth_challenge_url_value: users_passkey_challenge_path,
              passkey_auth_auth_url_value:      users_passkey_auth_path,
              passkey_auth_csrf_token_value:    @csrf_token
            }
          ) do
            button(
              type: "button",
              class: "w-full inline-flex items-center justify-center gap-2 rounded-xl px-4 py-3.5 " \
                     "text-[13.5px] font-semibold text-gray-700 bg-white border border-gray-200 " \
                     "hover:bg-gray-50 transition-colors cursor-pointer shadow-sm",
              data: { action: "click->passkey-auth#authenticate" }
            ) do
              raw safe('<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/></svg>')
              plain "Sign in with a passkey"
            end
          end
        end

        google_oauth_button

        render Auth::SsoButton.new(check_url: sso_check_path, initiate_url: sso_initiate_path)
        end # sso-domain controller div

        p class: "text-center text-[12px] text-gray-500 mt-2" do
          plain "Don't have an account? "
          a(href: new_merchant_registration_path,
            class: "font-semibold text-amber-600 hover:text-amber-700 transition-colors") do
            plain "Create account"
          end
        end
      end
    end

    private

    def google_oauth_button
      div(class: "flex items-center gap-3 mt-4") do
        div(class: "flex-1 h-px bg-gray-200")
        span(class: "text-[11px] text-gray-400 font-medium flex-shrink-0") { plain "or" }
        div(class: "flex-1 h-px bg-gray-200")
      end

      form action: user_google_oauth2_omniauth_authorize_path, method: "post", class: "mt-3",
           data: { turbo: "false" } do
        input type: "hidden", name: "authenticity_token", value: @csrf_token
        button(
          type:  "submit",
          class: "w-full flex items-center justify-center gap-3 px-4 py-2.5 " \
                 "border border-gray-300 rounded-xl bg-white hover:bg-gray-50 " \
                 "text-[13.5px] font-semibold text-gray-700 transition-colors shadow-sm"
        ) do
          google_g_svg
          plain "Continue with Google"
        end
      end
    end

    def google_g_svg
      raw safe(<<~SVG)
        <svg width="18" height="18" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
          <path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z"/>
          <path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"/>
          <path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l3.66-2.84z"/>
          <path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z"/>
        </svg>
      SVG
    end
  end
end
