# frozen_string_literal: true

module Developers
  class KeyFormView < ApplicationComponent
    include UI::Theme

    ENVIRONMENTS = [
      { value: "test",    label: "Simulation",  hint: "Internal simulator — instant synthetic responses, no real PSP needed",  gate: :none },
      { value: "sandbox", label: "Sandbox",     hint: "Uses real payment network staging environments for end-to-end integration testing", gate: :sandbox },
      { value: "live",    label: "Live",         hint: "Production environment — processes real transactions",                   gate: :live }
    ].freeze

    SCOPES = [
      { value: "payments:read",  label: "payments:read",  hint: "View payments, transactions and settlement data" },
      { value: "payments:write", label: "payments:write", hint: "Initiate and manage payment requests" },
      { value: "refunds:write",  label: "refunds:write",  hint: "Issue full or partial refunds" },
      { value: "webhooks:write", label: "webhooks:write", hint: "Create and manage webhook endpoints" },
      { value: "customers:read", label: "customers:read", hint: "Read customer and KYC profile data" }
    ].freeze

    def initialize(mode: "test", sandbox_enabled: false, live_enabled: false)
      @mode            = mode
      @sandbox_enabled = sandbox_enabled
      @live_enabled    = live_enabled
      # mode is the controller's best guess; validate it against what's actually available.
      @selected = if mode == "live" && live_enabled
        "live"
      elsif mode == "sandbox" && sandbox_enabled
        "sandbox"
      elsif sandbox_enabled
        "sandbox"
      else
        "test"
      end
    end

    def view_template
      turbo_frame_tag "drawer-frame", class: "flex flex-col h-full overflow-hidden" do
        render UI::Drawer::Header.new(
          title:    "Generate API key",
          subtitle: "Secret keys must be stored securely server-side. Publishable keys are safe for client code.",
          category: "Developers",
          icon:     :key,
          palette:  "brand"
        )

        form(action: developers_keys_path, method: "post",
             id: "generate-key-form",
             class: "flex-1 overflow-y-auto",
             data: { turbo_frame: "_top" }) do
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)

          # Key label
          render UI::Drawer::Section.new(
            title:   "Key name",
            icon:    :edit,
            palette: "brand",
            hint:    "Give this key a descriptive label so your team knows where it is used.",
            border:  true
          ) do
            render UI::InputField.new(
              name:        "label",
              label:       nil,
              placeholder: "e.g. Production checkout server",
              required:    true
            )
          end

          # Environment
          render UI::Drawer::Section.new(
            title:   "Environment",
            icon:    :layers,
            palette: "brand",
            hint:    "Determines which rail infrastructure the key routes requests through.",
            border:  true
          ) do
            div(class: "flex flex-col gap-2") do
              ENVIRONMENTS.each do |env|
                value      = env[:value]
                label_text = env[:label]
                hint       = env[:hint]
                locked     = (env[:gate] == :sandbox && !@sandbox_enabled) ||
                             (env[:gate] == :live    && !@live_enabled)
                card_id    = "key-env-#{value}"

                if locked
                  div(class: "flex items-start gap-3 px-3.5 py-3 rounded-xl border border-gray-100 " \
                              "bg-gray-50/60 opacity-60 cursor-not-allowed") do
                    div(class: "mt-0.5 w-[13px] h-[13px] flex-shrink-0 rounded-full border border-gray-300 bg-white")
                    div(class: "min-w-0 flex-1") do
                      div(class: "flex items-center gap-2") do
                        p(class: "text-[13px] font-semibold text-gray-500 leading-tight") { plain label_text }
                        lock_chip(env[:gate])
                      end
                      p(class: "text-[11.5px] text-gray-400 leading-snug mt-0.5") { plain hint }
                    end
                  end
                else
                  label(for: card_id,
                        class: "flex items-start gap-3 px-3.5 py-3 rounded-xl border border-gray-200 " \
                               "cursor-pointer transition-all hover:border-gray-300 " \
                               "has-[:checked]:border-[#3D47F5] has-[:checked]:bg-[rgba(61,71,245,0.03)]") do
                    input(type: "radio", name: "mode", value: value, id: card_id,
                          checked: value == @selected,
                          class: "mt-0.5 w-[13px] h-[13px] flex-shrink-0 cursor-pointer",
                          style: "accent-color:#{BRAND}")
                    div(class: "min-w-0") do
                      p(class: "text-[13px] font-semibold text-gray-800 leading-tight") { plain label_text }
                      p(class: "text-[11.5px] text-gray-500 leading-snug mt-0.5") { plain hint }
                    end
                  end
                end
              end
            end
          end

          # Key type
          render UI::Drawer::Section.new(
            title:   "Key type",
            icon:    :key,
            palette: "brand",
            hint:    "Publishable keys are safe for client-side code. Secret keys must stay server-side only.",
            border:  true
          ) do
            div(class: "flex gap-2") do
              [["secret", "Secret key", "Server-side only"], ["publishable", "Publishable key", "Client-side safe"]].each do |val, lbl, caption|
                label(class: "flex-1 flex items-start gap-2.5 px-3.5 py-3 rounded-xl border border-gray-200 " \
                             "cursor-pointer transition-all hover:border-gray-300 " \
                             "has-[:checked]:border-[#3D47F5] has-[:checked]:bg-[rgba(61,71,245,0.03)]") do
                  input(type: "radio", name: "kind", value: val, checked: val == "secret",
                        class: "mt-[2px] w-[13px] h-[13px] flex-shrink-0 cursor-pointer",
                        style: "accent-color:#{BRAND}")
                  div do
                    p(class: "text-[13px] font-semibold text-gray-800 leading-tight") { plain lbl }
                    p(class: "text-[11px] text-gray-500 leading-snug mt-0.5") { plain caption }
                  end
                end
              end
            end
          end

          # Permissions
          render UI::Drawer::Section.new(
            title:   "Permissions",
            icon:    :shield,
            palette: "purple",
            hint:    "Select the API scopes this credential is authorised to access.",
            border:  true
          ) do
            div(class: "flex flex-col gap-1.5") do
              SCOPES.each do |scope|
                label(class: "flex items-start gap-3 px-3 py-2.5 rounded-xl border border-gray-100 " \
                             "hover:bg-gray-50/70 cursor-pointer transition-colors") do
                  input(type: "checkbox", name: "scopes[]", value: scope[:value],
                        checked: true,
                        class: "mt-0.5 w-[13px] h-[13px] flex-shrink-0 cursor-pointer",
                        style: "accent-color:#{BRAND}")
                  div(class: "min-w-0") do
                    span(class: TYPE_MONO) { plain scope[:label] }
                    p(class: "#{TYPE_CAPTION} mt-0.5") { plain scope[:hint] }
                  end
                end
              end
            end
          end

          # Expiry
          render UI::Drawer::Section.new(
            title:   "Expiration",
            icon:    :clock,
            palette: "amber",
            hint:    "Automatically rotate or expire this key after a fixed duration.",
            border:  false
          ) do
            select(name: "expires_in", class: SELECT_FIELD) do
              option(value: "")    { plain "Never expires" }
              option(value: "30")  { plain "30 days" }
              option(value: "90")  { plain "90 days" }
              option(value: "365") { plain "1 year" }
            end
          end
        end

        div(class: "mt-auto flex-shrink-0 sticky bottom-0 z-10 border-t border-gray-100 bg-white px-6 py-4 flex items-center justify-between") do
          button(type: "button",
                 data: { action: "click->drawer#close" },
                 class: "text-[12.5px] text-gray-400 hover:text-gray-700 transition-colors bg-transparent border-0 cursor-pointer p-0") do
            plain "Cancel"
          end

          render UI::Button.new(variant: :primary, type: "submit", form: "generate-key-form") do
            render UI::Icon.new(:plus, class: ICON_SM)
            plain "Generate key"
          end
        end
      end
    end
    def lock_chip(gate)
      text = gate == :sandbox ? "Sandbox required" : "Live mode required"
      span(class: "inline-flex items-center gap-1 px-1.5 py-0.5 rounded text-[9.5px] font-semibold " \
                  "bg-gray-100 text-gray-400 uppercase tracking-wide") do
        render UI::Icon.new(:lock, class: "w-[8px] h-[8px] flex-shrink-0")
        plain text
      end
    end
  end
end
