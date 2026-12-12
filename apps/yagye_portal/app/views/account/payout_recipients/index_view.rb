# frozen_string_literal: true

module Account
  module PayoutRecipients
    class IndexView < ApplicationComponent
      include UI::Theme
      include Settings::SidebarConcern

      NETWORK_LABELS = {
        "mtn"        => "MTN Mobile Money",
        "telecel"    => "Telecel Cash",
        "airteltigo" => "AirtelTigo Money"
      }.freeze

      GHANA_BANKS = [
        [ "Select a bank…",                    ""         ],
        [ "Ghana Commercial Bank (GCB)",       "GCB"      ],
        [ "Absa Bank Ghana",                   "ABSA"     ],
        [ "Standard Chartered Ghana",          "SCB"      ],
        [ "Ecobank Ghana",                     "ECO"      ],
        [ "First Bank of Nigeria (FBN Ghana)", "FBN"      ],
        [ "Stanbic Bank Ghana",                "STANBIC"  ],
        [ "Zenith Bank Ghana",                 "ZENITH"   ],
        [ "CalBank",                           "CAL"      ],
        [ "Republic Bank Ghana",               "RBG"      ],
        [ "Agricultural Development Bank",     "ADB"      ],
        [ "National Investment Bank",          "NIB"      ],
        [ "Universal Merchant Bank",           "UMB"      ],
        [ "First Atlantic Bank",               "FAB"      ],
        [ "OmniBSIC Bank",                     "OMNIBSIC" ],
        [ "Société Générale Ghana",            "SGG"      ],
        [ "Access Bank Ghana",                 "ACCESS"   ],
        [ "Consolidated Bank Ghana",           "CBG"      ],
        [ "ARB Apex Bank",                     "ARB"      ],
        [ "Bank of Africa Ghana",              "BOA"      ],
        [ "Prudential Bank",                   "PBL"      ],
        [ "BSIC Ghana",                        "BSIC"     ],
        [ "Guaranty Trust Bank Ghana",         "GTB"      ]
      ].freeze

      def initialize(recipients: [], current_user: nil)
        @recipients   = recipients
        @current_user = current_user
      end

      def settings_active_tab = "payout_recipients"

      def view_template
        render Layout::Shell.new(
          active_nav:  :settings,
          title:       "Payout Recipients",
          breadcrumbs: [
            { label: "Settings", href: settings_path },
            { label: "Payout Recipients" }
          ]
        ) do
          div(class: "flex gap-10 items-start") do
            settings_sidebar
            div(class: "flex-1 min-w-0") { recipients_card }
          end
        end
      end

      private

      def recipients_card
        div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
          # Header
          div(class: "px-6 py-5 border-b border-gray-100 flex items-center justify-between") do
            div do
              p(class: TYPE_TITLE) { plain "Payout Recipients" }
              p(class: "#{TYPE_CAPTION} mt-[3px]") do
                plain "Third-party payees (sellers, drivers, agents) you can disburse funds to directly."
              end
            end
            if @recipients.any?
              active_count = @recipients.count { |r| r["active"] != false }
              span(class: "text-[11px] font-semibold px-2.5 py-1 rounded-full bg-blue-50 text-blue-700") do
                plain "#{active_count} active #{active_count == 1 ? 'recipient' : 'recipients'}"
              end
            end
          end

          # Rows
          if @recipients.empty?
            div(class: "px-6 py-10 flex flex-col items-center gap-2 text-center") do
              div(class: "w-10 h-10 rounded-xl flex items-center justify-center mb-1",
                  style: "background:#{TINT_BRAND}") do
                span(class: "flex w-5 h-5", style: "color:#{BRAND}") do
                  render UI::Icon.new(:users, class: "w-full h-full")
                end
              end
              p(class: "#{TYPE_BODY_MD} mb-1") { plain "No recipients yet" }
              p(class: TYPE_CAPTION) { plain "Add a recipient below to start sending marketplace disbursements." }
            end
          else
            div(class: "divide-rows") do
              @recipients.each { |r| recipient_row(r) }
            end
          end

          # Add recipient — inline expandable
          div(class: "border-t border-gray-100") do
            details(class: "group") do
              summary(class: "px-6 py-4 cursor-pointer list-none flex items-center gap-2 " \
                             "text-[12.5px] font-semibold select-none hover:bg-gray-50 transition-colors",
                      style: "color:#{BRAND}") do
                span(class: "flex w-[13px] h-[13px]", style: "color:#{BRAND}") do
                  render UI::Icon.new(:plus, class: "w-full h-full")
                end
                plain "Add recipient"
              end
              div(class: "px-6 pb-6") { add_recipient_form }
            end
          end
        end
      end

      def recipient_row(r)
        kind      = r["kind"].to_s
        name      = r["recipient_name"].to_s
        label_txt = r["label"].to_s.presence
        active    = r["active"] != false
        public_id = r["id"].to_s

        div(class: "flex items-start gap-3 px-5 py-[13px] #{active ? '' : 'opacity-60'}",
            data: { controller: "inline-edit" }) do
          # Kind icon box
          div(class: "w-[30px] h-[30px] rounded-[9px] flex-shrink-0 flex items-center justify-center mt-[2px]",
              style: "background:#{TINT_BRAND};border:1px solid rgba(61,71,245,0.14)") do
            icon = kind == "bank" ? :bank : :smartphone
            span(class: "flex w-[13px] h-[13px]", style: "color:#{BRAND}") do
              render UI::Icon.new(icon, class: "w-full h-full")
            end
          end

          # Details — display ↔ edit
          div(class: "flex-1 min-w-0") do
            # Display state
            div(data: { inline_edit_target: "display" }) do
              div(class: "flex items-center gap-2 flex-wrap") do
                p(class: "text-[12.5px] font-semibold text-gray-800 leading-tight") { plain name }
                kind_badge(kind)
                inactive_badge unless active
              end
              p(class: "#{TYPE_CAPTION} mt-[2px]") { plain label_txt } if label_txt
            end

            # Edit form (hidden by default)
            div(hidden: true, data: { inline_edit_target: "form" }) do
              form(action: payout_recipient_path(public_id), method: :post,
                   class: "flex flex-col gap-3 pt-1") do
                input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
                input(type: "hidden", name: "_method",            value: "patch")
                div(class: "grid grid-cols-2 gap-2") do
                  inline_field("recipient_name", "Name",           name)
                  inline_field("label",          "Label (opt.)",   label_txt.to_s)
                end
                div(class: "flex items-center gap-3 pt-1") do
                  render UI::Button.new(variant: :primary, type: "submit", size: :sm) do
                    plain "Save"
                  end
                  button(type: "button",
                         class: "text-[12.5px] font-medium text-gray-400 hover:text-gray-700 " \
                                "transition-colors bg-transparent border-0 cursor-pointer p-0",
                         data: { action: "click->inline-edit#cancel" }) do
                    plain "Cancel"
                  end
                end
              end
            end
          end

          # Action buttons — always visible
          div(class: "flex items-center gap-2 flex-shrink-0 mt-[2px]") do
            # Edit trigger (hides when editing)
            div(data: { inline_edit_target: "trigger" }) do
              render UI::Button.new(variant: :secondary, size: :sm,
                     data: { action: "click->inline-edit#edit" }) do
                render UI::Icon.new(:edit, class: ICON_SM)
                plain "Edit"
              end
            end

            # Disable → opens confirmation modal; Re-enable → direct form post
            if active
              render UI::Button.new(variant: :secondary, size: :sm,
                     href: disable_modal_payout_recipient_path(public_id, name: name, kind: kind),
                     data: { turbo_frame: "modal-frame" }) do
                render UI::Icon.new(:eye_off, class: ICON_SM)
                plain "Disable"
              end
            else
              form(action: enable_payout_recipient_path(public_id), method: :post) do
                input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
                render UI::Button.new(variant: :secondary, size: :sm, type: "submit") do
                  render UI::Icon.new(:eye, class: ICON_SM)
                  plain "Enable"
                end
              end
            end
          end
        end
      end

      def add_recipient_form
        div(data: {
          controller:          "tabs",
          tabs_active_value:   "mobile_money",
          tabs_active_class:   "bg-white shadow-sm text-gray-900 font-semibold",
          tabs_inactive_class: "text-gray-500 font-medium"
        }) do
          div(class: "flex gap-1 p-1 rounded-xl bg-gray-100 mb-5") do
            [ [ "mobile_money", "Mobile Money" ], [ "bank", "Bank Account" ] ].each do |(key, lbl)|
              button(type: "button",
                     class: "flex-1 py-2 px-4 rounded-lg text-[13px] transition-all",
                     data: { action: "click->tabs#show", tabs_target: "tab", tabs_panel_param: key }) do
                plain lbl
              end
            end
          end

          # MoMo
          form(action: payout_recipients_path, method: :post,
               data: { tabs_target: "panel", tabs_id: "mobile_money" }) do
            input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
            input(type: "hidden", name: "kind", value: "mobile_money")
            div(class: "space-y-4") do
              field_row("Recipient Name") { input(type: "text",  name: "recipient_name", required: true,  placeholder: "e.g. Kwame Mensah",  class: INPUT_FIELD) }
              field_row("Label (optional)") { input(type: "text", name: "label",                            placeholder: "e.g. Driver #42",    class: INPUT_FIELD) }
              field_row("Network") do
                select(name: "network", class: SELECT_FIELD) do
                  NETWORK_LABELS.each { |key, lbl| option(value: key) { plain lbl } }
                end
              end
              field_row("Mobile Money Number") { input(type: "tel", name: "msisdn", placeholder: "024 000 0000", class: INPUT_FIELD) }
              button(type: "submit", class: "#{BTN_PRIMARY} w-full justify-center") { plain "Add recipient" }
            end
          end

          # Bank
          form(action: payout_recipients_path, method: :post, hidden: true,
               data: { tabs_target: "panel", tabs_id: "bank" }) do
            input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
            input(type: "hidden", name: "kind", value: "bank")
            div(class: "space-y-4") do
              field_row("Recipient Name") { input(type: "text", name: "recipient_name", required: true, placeholder: "e.g. Ama Asante",   class: INPUT_FIELD) }
              field_row("Label (optional)") { input(type: "text", name: "label",                          placeholder: "e.g. Vendor #12",   class: INPUT_FIELD) }
              field_row("Bank") do
                select(name: "bank_code", class: SELECT_FIELD) do
                  GHANA_BANKS.each { |(lbl, val)| option(value: val) { plain lbl } }
                end
              end
              field_row("Account Number") { input(type: "text", name: "account_number", placeholder: "1234567890", class: INPUT_FIELD, autocomplete: "off") }
              field_row("Account Name")   { input(type: "text", name: "account_name",   placeholder: "Name on the account", class: INPUT_FIELD) }
              button(type: "submit", class: "#{BTN_PRIMARY} w-full justify-center") { plain "Add recipient" }
            end
          end
        end
      end

      # ── Helpers ───────────────────────────────────────────────────────────────

      def inline_field(name, label, value)
        div(class: "flex flex-col gap-1") do
          label(for: name,
                class: "text-[10.5px] font-semibold text-gray-400 uppercase tracking-widest") do
            plain label
          end
          input(id: name, name: name, type: "text", value: value,
                class: "rounded-xl border border-gray-200 bg-gray-50 px-3 py-[7px] text-[13px] " \
                       "font-medium text-gray-900 outline-none focus:bg-white focus:border-blue-400 " \
                       "focus:ring-2 focus:ring-blue-500/10 transition-all w-full")
        end
      end

      def field_row(label_text, &block)
        div do
          label(class: "block #{TYPE_LABEL} mb-1.5") { plain label_text }
          yield
        end
      end

      def kind_badge(kind)
        label = kind == "mobile_money" ? "Mobile Money" : "Bank"
        cls   = kind == "mobile_money" ? STATUS_INFO : STATUS_NEUTRAL
        span(class: "text-[10px] font-bold px-[6px] py-[2px] rounded-full #{cls}") { plain label }
      end

      def inactive_badge
        span(class: "text-[10px] font-bold px-[6px] py-[2px] rounded-full bg-amber-50 text-amber-600") do
          plain "Disabled"
        end
      end
    end
  end
end
