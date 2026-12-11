# frozen_string_literal: true

module Account
  module PayoutRecipients
    class NewView < ApplicationComponent
      include UI::Theme

      NETWORK_OPTIONS = [
        [ "MTN Mobile Money",  "mtn"        ],
        [ "Telecel Cash",      "telecel"     ],
        [ "AirtelTigo Money",  "airteltigo" ]
      ].freeze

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

      def initialize(in_drawer: false)
        @in_drawer = in_drawer
      end

      def view_template
        if @in_drawer
          turbo_frame_tag("drawer-frame") { drawer_content }
        else
          render Layout::Shell.new(
            active_nav:  :settings,
            title:       "Add Recipient",
            breadcrumbs: [
              { label: "Settings", href: settings_path },
              { label: "Payout Recipients", href: payout_recipients_path },
              { label: "Add Recipient" }
            ]
          ) do
            drawer_content
          end
        end
      end

      private

      def drawer_content
        div(class: "max-w-lg mx-auto py-6 px-4") do
          p(class: "#{TYPE_TITLE} mb-1") { plain "Add Payout Recipient" }
          p(class: "#{TYPE_CAPTION} mb-6") do
            plain "Recipients are third-party payees (sellers, drivers, agents) you send funds to directly."
          end

          form(action: payout_recipients_path, method: :post,
               data: { controller: "payout-recipient-form" }) do
            input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
            div(class: "flex flex-col gap-4") do
              field_group("Recipient Name", required: true) do
                input(type: "text", name: "recipient_name", required: true,
                      placeholder: "e.g. Kwame Mensah",
                      class: INPUT_FIELD)
              end

              field_group("Label (optional)") do
                input(type: "text", name: "label",
                      placeholder: "e.g. Driver #42",
                      class: INPUT_FIELD)
              end

              field_group("Account Type", required: true) do
                div(class: "flex gap-3") do
                  [
                    ["mobile_money", "Mobile Money"],
                    ["bank",         "Bank Account"]
                  ].each do |(val, label)|
                    label(class: "flex items-center gap-2 cursor-pointer") do
                      input(type: "radio", name: "kind", value: val,
                            checked: val == "mobile_money",
                            data: { action: "change->payout-recipient-form#toggleFields" })
                      span(class: TYPE_BODY_MD) { plain label }
                    end
                  end
                end
              end

              div(data: { payout_recipient_form_target: "momoFields" }) do
                field_group("Mobile Number", required: true) do
                  input(type: "tel", name: "msisdn", placeholder: "024XXXXXXX", class: INPUT_FIELD)
                end
                field_group("Network", required: true) do
                  select(name: "network", class: INPUT_FIELD) do
                    NETWORK_OPTIONS.each do |(label, val)|
                      option(value: val) { plain label }
                    end
                  end
                end
              end

              div(class: "hidden", data: { payout_recipient_form_target: "bankFields" }) do
                field_group("Account Number", required: true) do
                  input(type: "text", name: "account_number", placeholder: "10-digit account number",
                        class: INPUT_FIELD)
                end
                field_group("Account Name", required: true) do
                  input(type: "text", name: "account_name", placeholder: "Name on account",
                        class: INPUT_FIELD)
                end
                field_group("Bank", required: true) do
                  select(name: "bank_code", class: INPUT_FIELD) do
                    GHANA_BANKS.each do |(label, val)|
                      option(value: val) { plain label }
                    end
                  end
                end
              end

              div(class: "flex gap-3 pt-2") do
                button(type: "submit", class: BTN_PRIMARY) { plain "Add Recipient" }
                a(href: payout_recipients_path, class: BTN_SECONDARY) { plain "Cancel" }
              end
            end
          end
        end
      end

      def field_group(label_text, required: false, &block)
        div do
          label(class: "#{TYPE_LABEL} mb-1 block") do
            plain label_text
            span(class: "text-red-500 ml-0.5") { plain "*" } if required
          end
          yield
        end
      end
    end
  end
end
