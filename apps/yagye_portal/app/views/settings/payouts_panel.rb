# frozen_string_literal: true

module Settings
  class PayoutsPanel < ApplicationComponent
    include UI::Theme

    WEEKDAY_NAMES = %w[_ Monday Tuesday Wednesday Thursday Friday Saturday Sunday].freeze

    NETWORK_LABELS = {
      "mtn"        => "MTN Mobile Money",
      "telecel"    => "Telecel Cash",
      "airteltigo" => "AirtelTigo Money"
    }.freeze

    GHANA_BANKS = [
      [ "Select a bank…",                    ""        ],
      [ "Ghana Commercial Bank (GCB)",       "GCB"     ],
      [ "Absa Bank Ghana",                   "ABSA"    ],
      [ "Standard Chartered Ghana",          "SCB"     ],
      [ "Ecobank Ghana",                     "ECO"     ],
      [ "First Bank of Nigeria (FBN Ghana)", "FBN"     ],
      [ "Stanbic Bank Ghana",                "STANBIC" ],
      [ "Zenith Bank Ghana",                 "ZENITH"  ],
      [ "CalBank",                           "CAL"     ],
      [ "Republic Bank Ghana",               "RBG"     ],
      [ "Agricultural Development Bank",     "ADB"     ],
      [ "National Investment Bank",          "NIB"     ],
      [ "Universal Merchant Bank",           "UMB"     ],
      [ "First Atlantic Bank",               "FAB"     ],
      [ "OmniBSIC Bank",                     "OMNIBSIC" ],
      [ "Société Générale Ghana",            "SGG"     ],
      [ "Access Bank Ghana",                 "ACCESS"  ],
      [ "Consolidated Bank Ghana",           "CBG"     ],
      [ "ARB Apex Bank",                     "ARB"     ],
      [ "Bank of Africa Ghana",              "BOA"     ],
      [ "Prudential Bank",                   "PBL"     ],
      [ "BSIC Ghana",                        "BSIC"    ],
      [ "Guaranty Trust Bank Ghana",         "GTB"     ]
    ].freeze

    def initialize(controls: {}, next_value_date: nil, unsettled_amount: 0, currency: "GHS",
                   destinations: [], current_user: nil, merchant_code: nil)
      @controls        = controls
      @next_value_date = next_value_date
      @unsettled       = unsettled_amount.to_i
      @currency        = currency
      @destinations    = destinations
      @current_user    = current_user
      @merchant_code   = merchant_code
    end

    def view_template
      div(class: "flex flex-col gap-5") do
        destinations_card
        schedule_card
        balance_card
      end
    end

    private

    # ── Destinations ──────────────────────────────────────────────────────────

    def destinations_card
      div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
        # Header
        div(class: "px-6 py-5 border-b border-gray-100 flex items-center justify-between") do
          div do
            p(class: TYPE_TITLE) { plain "Payout Destinations" }
            p(class: "#{TYPE_CAPTION} mt-[3px]") do
              plain "Bank accounts and mobile wallets that receive your settled funds."
            end
          end
          if @destinations.any?
            span(class: "text-[11px] font-semibold px-2.5 py-1 rounded-full bg-green-50 text-green-700") do
              plain "#{@destinations.count} #{@destinations.count == 1 ? 'account' : 'accounts'}"
            end
          end
        end

        # Destination rows
        if @destinations.empty?
          div(class: "px-6 py-10 flex flex-col items-center gap-2 text-center") do
            div(class: "w-10 h-10 rounded-xl flex items-center justify-center mb-1",
                style: "background:#{TINT_GREEN};border:1px solid rgba(22,163,74,0.15)") do
              span(class: "flex w-[18px] h-[18px]", style: "color:#{GREEN}") do
                render UI::Icon.new(:bank, class: "w-full h-full")
              end
            end
            p(class: "#{TYPE_BODY_MD} mb-1") { plain "No payout accounts yet" }
            p(class: TYPE_CAPTION) do
              plain "Add a mobile money wallet or bank account to receive your settlements."
            end
          end
        else
          div(class: "divide-y divide-gray-50") do
            @destinations.each { |dest| destination_row(dest) }
          end
        end

        # Add account — always-visible expandable at the bottom of the card
        div(class: "border-t border-gray-100") do
          details(class: "group") do
            summary(class: "px-6 py-4 cursor-pointer list-none flex items-center gap-2 " \
                           "text-[12.5px] font-semibold select-none hover:bg-gray-50 transition-colors",
                    style: "color:#{BRAND}") do
              span(class: "flex w-[13px] h-[13px]", style: "color:#{BRAND}") do
                render UI::Icon.new(:plus, class: "w-full h-full")
              end
              plain "Add account"
            end

            div(class: "px-6 pb-6") do
              add_destination_form
            end
          end
        end
      end
    end

    def destination_row(dest)
      is_default   = dest["is_default"]
      verify_state = dest["verification_state"] || "unverified"

      div(class: "px-6 py-4 flex items-center gap-4") do
        # Kind icon
        div(class: "w-9 h-9 rounded-xl flex items-center justify-center flex-shrink-0",
            style: "background:#{TINT_BRAND}") do
          span(class: "flex w-[17px] h-[17px]", style: "color:#{BRAND}") do
            render UI::Icon.new(dest["kind"] == "bank" ? :bank : :smartphone, class: "w-full h-full")
          end
        end

        # Details
        div(class: "flex-1 min-w-0") do
          div(class: "flex items-center gap-2 flex-wrap") do
            p(class: "text-[13px] font-semibold text-gray-800 truncate") do
              plain destination_label(dest)
            end
            if is_default
              span(class: "text-[10px] font-bold px-[6px] py-[2px] rounded-full",
                   style: "color:#{BRAND};background:#{TINT_BRAND}") { plain "Default" }
            end
            verification_badge(verify_state)
          end
          p(class: "#{TYPE_CAPTION} mt-[2px] font-mono truncate") { plain dest["masked_account"].to_s }
          if dest["added_by"].present? || dest["verified_by"].present?
            p(class: "#{TYPE_CAPTION} mt-[2px]") do
              parts = []
              parts << "Added by #{dest['added_by_name'] || dest['added_by']}"     if dest["added_by"].present?
              if dest["verified_by"].present?
                label = dest["verified_by"] == "system" ? "Auto-verified (test mode)" : "Verified by #{dest['verified_by_name'] || dest['verified_by']}"
                parts << label
              end
              plain parts.join(" · ")
            end
          end
        end

        # Actions
        div(class: "flex items-center gap-2 flex-shrink-0") do
          unless is_default
            form(action: settings_payout_destination_default_path(dest["id"]), method: "post") do
              input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
              render UI::Button.new(variant: :secondary, type: "submit") { plain "Set default" }
            end
          end

          render UI::Button.new(variant: :secondary, size: :sm,
                 href: remove_modal_settings_payout_destination_path(dest["id"]),
                 data: { turbo_frame: "modal-frame" }) do
            render UI::Icon.new(:x, class: ICON_SM)
            plain "Remove"
          end

          if @current_user&.internal_staff? && verify_state == "unverified"
            a(href: verify_modal_settings_payout_destination_path(dest["id"],
                     merchant_code: @merchant_code),
              class: "text-[12px] font-medium px-3 py-1.5 rounded-[8px] border " \
                     "border-green-200 bg-green-50 text-green-700 hover:bg-green-100 " \
                     "transition-colors no-underline",
              data: { turbo_frame: "modal-frame" }) do
              plain "Verify"
            end
            a(href: reject_modal_settings_payout_destination_path(dest["id"],
                     merchant_code: @merchant_code),
              class: "text-[12px] font-medium px-3 py-1.5 rounded-[8px] border " \
                     "border-red-200 bg-red-50 text-red-700 hover:bg-red-100 " \
                     "transition-colors no-underline",
              data: { turbo_frame: "modal-frame" }) do
              plain "Reject"
            end
          end
        end
      end
    end

    def add_destination_form
      div(data: {
        controller: "tabs",
        tabs_active_value: "mobile_money",
        tabs_active_class: "bg-white shadow-sm text-gray-900 font-semibold",
        tabs_inactive_class: "text-gray-500 font-medium"
      }) do
        # Tab switcher — pill style
        div(class: "flex gap-1 p-1 rounded-xl bg-gray-100 mb-5") do
          [ [ "mobile_money", "Mobile Money" ], [ "bank", "Bank Account" ] ].each do |(key, label)|
            button(type: "button",
                   class: "flex-1 py-2 px-4 rounded-lg text-[13px] transition-all",
                   data: {
                     action:            "click->tabs#show",
                     tabs_target:       "tab",
                     tabs_panel_param:  key
                   }) { plain label }
          end
        end

        # MoMo form
        form(action: settings_payout_destinations_path, method: "post",
             data: { tabs_target: "panel", tabs_id: "mobile_money" }) do
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
          input(type: "hidden", name: "kind",               value: "mobile_money")
          div(class: "space-y-4") do
            div do
              label(class: "block #{TYPE_LABEL} mb-1.5") { plain "Network" }
              select(name: "network", class: SELECT_FIELD) do
                NETWORK_LABELS.each { |key, lbl| option(value: key) { plain lbl } }
              end
            end
            div do
              label(class: "block #{TYPE_LABEL} mb-1.5") { plain "Mobile Money Number" }
              input(type: "tel", name: "msisdn", placeholder: "024 000 0000", class: INPUT_FIELD)
            end
            attestation_checkbox
            render UI::Button.new(variant: :primary, type: "submit", class: "w-full justify-center") do
              plain "Add account"
            end
          end
        end

        # Bank form — hidden until tab switch
        form(action: settings_payout_destinations_path, method: "post",
             hidden: true,
             data: { tabs_target: "panel", tabs_id: "bank" }) do
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
          input(type: "hidden", name: "kind",               value: "bank")
          div(class: "space-y-4") do
            div do
              label(class: "block #{TYPE_LABEL} mb-1.5") { plain "Bank" }
              select(name: "bank_code", class: SELECT_FIELD) do
                GHANA_BANKS.each { |(lbl, val)| option(value: val) { plain lbl } }
              end
            end
            div do
              label(class: "block #{TYPE_LABEL} mb-1.5") { plain "Account Number" }
              input(type: "text", name: "account_number", placeholder: "1234567890",
                    class: INPUT_FIELD, autocomplete: "off")
            end
            div do
              label(class: "block #{TYPE_LABEL} mb-1.5") { plain "Confirm Account Number" }
              input(type: "text", name: "account_number_confirmation", placeholder: "1234567890",
                    class: INPUT_FIELD, autocomplete: "off")
            end
            div do
              label(class: "block #{TYPE_LABEL} mb-1.5") { plain "Account Name" }
              input(type: "text", name: "account_name", placeholder: "Business name on account", class: INPUT_FIELD)
            end
            attestation_checkbox
            render UI::Button.new(variant: :primary, type: "submit", class: "w-full justify-center") do
              plain "Add account"
            end
          end
        end
      end
    end

    def attestation_checkbox
      div(class: "flex items-start gap-3 p-3 rounded-xl bg-gray-50 border border-gray-200") do
        input(type: "checkbox", name: "owner_attestation", value: "1", required: true,
              class: "mt-[2px] flex-shrink-0 accent-[#{BRAND}] cursor-pointer")
        p(class: "text-[12px] text-gray-600 leading-relaxed") do
          plain "I confirm that I am the sole owner of this account and that it is not " \
                "owned or controlled by any third party. I authorise Yagye to disburse " \
                "settlement funds to this account on my behalf."
        end
      end
    end

    def verification_badge(state)
      color, bg, label = case state
      when "verified"           then [ GREEN, TINT_GREEN, "Verified" ]
      when "micro_deposit_sent" then [ AMBER, TINT_AMBER, "Pending verification" ]
      when "failed"             then [ RED,   TINT_RED,   "Verification failed" ]
      else                           [ AMBER, TINT_AMBER, "Unverified" ]
      end
      span(class: "text-[10px] font-bold px-[6px] py-[2px] rounded-full",
           style: "color:#{color};background:#{bg}") { plain label }
    end

    def destination_label(dest)
      if dest["kind"] == "mobile_money"
        NETWORK_LABELS[dest["network"]] || dest["network"] || "Mobile Money"
      else
        dest["account_name"].presence || "Bank Account"
      end
    end

    # ── Schedule ──────────────────────────────────────────────────────────────

    def frequency      = @controls["settlement_frequency"] || "daily"
    def settlement_day = @controls["settlement_day"].to_i

    def schedule_label
      case frequency
      when "weekly"
        "Every #{WEEKDAY_NAMES[settlement_day] || 'Monday'}"
      when "monthly"
        "#{settlement_day.ordinalize} of each month"
      else
        "Every business day"
      end
    end

    def schedule_card
      div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
        div(class: "px-6 py-5 border-b border-gray-100") do
          p(class: TYPE_TITLE) { plain "Payout Schedule" }
          p(class: "#{TYPE_CAPTION} mt-[3px]") do
            plain "When your settled funds are released to your accounts."
          end
        end

        div(class: "px-6 py-5") do
          render UI::DetailList.new do |list|
            list.row("Frequency") do
              span(class: "text-[13px] font-semibold text-gray-800") { plain schedule_label }
            end
            list.row("Next expected") do
              if @next_value_date
                span(class: "text-[13px] font-semibold text-gray-800") do
                  plain fmt_date(@next_value_date)
                end
              else
                span(class: TYPE_CAPTION) { plain "No pending settlement" }
              end
            end
          end
        end

        div(class: "px-6 py-4 bg-gray-50 border-t border-gray-100 flex items-center gap-2") do
          render UI::Icon.new(:info_circle, class: "w-[13px] h-[13px] flex-shrink-0 text-gray-400")
          p(class: TYPE_CAPTION) do
            plain "To change your payout schedule, contact your account manager or "
            a(href: "mailto:support@yagye.com",
              class: "underline text-gray-500 hover:text-gray-700") { plain "support@yagye.com" }
            plain "."
          end
        end
      end
    end

    # ── Balance ───────────────────────────────────────────────────────────────

    def balance_card
      div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
        div(class: "px-6 py-5 border-b border-gray-100") do
          p(class: TYPE_TITLE) { plain "Unsettled Balance" }
          p(class: "#{TYPE_CAPTION} mt-[3px]") do
            plain "Funds collected and awaiting disbursement."
          end
        end

        div(class: "px-6 py-6 flex items-end gap-3") do
          p(class: "text-[32px] font-extrabold tabular-nums tracking-tight leading-none",
            style: "color:#{@unsettled.positive? ? AMBER : GREEN}") do
            plain format_money(@unsettled, currency: @currency)
          end
          p(class: "#{TYPE_CAPTION} pb-1") { plain "awaiting next settlement" }
        end
      end
    end
  end
end
