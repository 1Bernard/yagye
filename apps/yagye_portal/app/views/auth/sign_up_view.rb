# frozen_string_literal: true

module Auth
  class SignUpView < ApplicationComponent
    include UI::Theme

    AFRICAN_COUNTRIES = [
      [ "Ghana",        "GH" ],
      [ "Nigeria",      "NG" ],
      [ "Kenya",        "KE" ],
      [ "Uganda",       "UG" ],
      [ "Tanzania",     "TZ" ],
      [ "South Africa", "ZA" ],
      [ "Côte d'Ivoire","CI" ],
      [ "Senegal",      "SN" ],
      [ "Cameroon",     "CM" ],
      [ "Rwanda",       "RW" ],
      [ "Guinea",       "GN" ]
    ].freeze

    def initialize(user:, csrf_token:, business_name: "", country: "")
      @user          = user
      @csrf_token    = csrf_token
      @business_name = business_name
      @country       = country
    end

    def view_template
      render Auth::Shell.new(
        title:    "Start accepting payments across Africa",
        subtitle: "Create your account and get sandbox access in seconds"
      ) do
        render UI::ErrorSummary.new(errors: @user.errors)

        form action: merchant_registration_path, method: :post, class: "space-y-4" do
          input type: :hidden, name: "authenticity_token", value: @csrf_token

          # ── Name row ─────────────────────────────────────────────────────────
          div class: "grid grid-cols-2 gap-3" do
            render UI::InputField.new(
              name:         "user[first_name]",
              id:           "user_first_name",
              label:        "First name",
              type:         "text",
              value:        @user.first_name.to_s,
              icon:         :user,
              autocomplete: "given-name",
              autofocus:    true,
              required:     true,
              placeholder:  "Kofi"
            )
            render UI::InputField.new(
              name:         "user[last_name]",
              id:           "user_last_name",
              label:        "Last name",
              type:         "text",
              value:        @user.last_name.to_s,
              autocomplete: "family-name",
              required:     true,
              placeholder:  "Mensah"
            )
          end

          # ── Business name ─────────────────────────────────────────────────────
          render UI::InputField.new(
            name:         "business_name",
            id:           "business_name",
            label:        "Business name",
            type:         "text",
            value:        @business_name,
            icon:         :building,
            autocomplete: "organization",
            required:     true,
            placeholder:  "Acme Ltd."
          )

          # ── Email ─────────────────────────────────────────────────────────────
          render UI::InputField.new(
            name:         "user[email]",
            id:           "user_email",
            label:        "Work email",
            type:         "email",
            value:        @user.email.to_s,
            icon:         :mail,
            autocomplete: "email",
            required:     true,
            placeholder:  "you@company.com"
          )

          # ── Country ───────────────────────────────────────────────────────────
          div do
            label(for: "country", class: TEXT_LABEL) { plain "Country" }
            div class: "mt-1.5" do
              select(
                name:     "country",
                id:       "country",
                class:    SELECT_FIELD,
                required: true
              ) do
                option(value: "", disabled: true, selected: @country.blank?) do
                  plain "Select your country"
                end
                AFRICAN_COUNTRIES.each do |(country_name, code)|
                  option(value: code, selected: @country == code) { plain country_name }
                end
              end
            end
          end

          # ── Password (with show/hide — no confirm field needed) ───────────────
          render UI::InputField.new(
            name:              "user[password]",
            id:                "user_password",
            label:             "Password",
            type:              "password",
            icon:              :lock,
            toggle_visibility: true,
            autocomplete:      "new-password",
            required:          true,
            placeholder:       "Min. 8 characters"
          )

          # ── Terms notice ──────────────────────────────────────────────────────
          p class: "text-[11px] text-gray-400 leading-relaxed" do
            plain "By creating an account you agree to Yagye's "
            a(href: "#", class: "text-blue-600 hover:underline") { plain "Terms of Service" }
            plain " and "
            a(href: "#", class: "text-blue-600 hover:underline") { plain "Privacy Policy" }
            plain "."
          end

          # ── Submit ────────────────────────────────────────────────────────────
          div do
            button(
              type:  :submit,
              class: "w-full inline-flex items-center justify-center rounded-xl px-4 py-3.5 " \
                     "text-sm font-semibold text-white transition-opacity hover:opacity-90 shadow-lg",
              style: "background-color: #{BRAND}",
              data:  {
                controller: "loading-button",
                action: "click->loading-button#start",
                loading_button_loading_text_value: "Creating account…"
              }
            ) do
              render UI::Icon.new(:spinner, class: "w-4 h-4 mr-2 animate-spin hidden",
                                            data: { loading_button_target: "spinner" })
              span(data: { loading_button_target: "label" }) { plain "Create free account" }
              render UI::Icon.new(:arrow_right, class: "w-4 h-4 ml-1")
            end

            div class: "flex items-center justify-center gap-1.5 mt-3.5 text-gray-500" do
              render UI::Icon.new(:shield, class: "w-3.5 h-3.5")
              span class: "text-[11px]" do
                plain "Secured with 256-bit TLS encryption"
              end
            end
          end
        end

        google_oauth_button

        # ── Sign in link ──────────────────────────────────────────────────────
        p class: "text-center text-[12px] text-gray-500 mt-2" do
          plain "Already have an account? "
          a(href: new_user_session_path,
            class: "font-semibold text-amber-600 hover:text-amber-700 transition-colors") do
            plain "Sign in"
          end
        end
      end
    end

    private

    def google_oauth_button
      div(class: "flex items-center gap-3") do
        div(class: "flex-1 h-px bg-gray-200")
        span(class: "text-[11px] text-gray-400 font-medium flex-shrink-0") { plain "or" }
        div(class: "flex-1 h-px bg-gray-200")
      end

      form action: user_google_oauth2_omniauth_authorize_path, method: "post",
           data: { turbo: "false" } do
        input type: "hidden", name: "authenticity_token", value: @csrf_token
        button(
          type:  "submit",
          class: "w-full flex items-center justify-center gap-3 px-4 py-2.5 " \
                 "border border-gray-300 rounded-xl bg-white hover:bg-gray-50 " \
                 "text-[13.5px] font-semibold text-gray-700 transition-colors shadow-sm"
        ) do
          raw safe(<<~SVG)
            <svg width="18" height="18" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
              <path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z"/>
              <path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"/>
              <path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l3.66-2.84z"/>
              <path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z"/>
            </svg>
          SVG
          plain "Sign up with Google"
        end
      end
    end

  end
end
