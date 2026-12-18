# frozen_string_literal: true

module Payments
  module Disbursements
    class NewView < ApplicationComponent
      include UI::Theme

      def initialize(recipients:, in_drawer: false)
        @recipients = recipients
        @in_drawer  = in_drawer
      end

      def view_template
        if @in_drawer
          turbo_frame_tag("drawer-frame", class: "flex flex-col h-full overflow-hidden") do
            drawer_contents(standalone: false)
          end
        else
          render Layout::Shell.new(
            active_nav:  :disbursements,
            title:       "New Disbursement",
            breadcrumbs: [
              { label: "Disbursements", href: disbursements_path },
              { label: "New Disbursement" }
            ]
          ) do
            div(class: "max-w-xl mx-auto") do
              div(class: "#{SURFACE_CARD} overflow-hidden flex flex-col") do
                drawer_contents(standalone: true)
              end
            end
          end
        end
      end

      private

      def drawer_contents(standalone: false)
        render UI::Drawer::Header.new(
          title:        "Send disbursement",
          subtitle:     "Transfer funds directly to a pre-approved recipient.",
          category:     "Marketplace",
          icon:         :arrow_up,
          palette:      "brand",
          close_action: standalone ? nil : "click->drawer#close"
        )

        if @recipients.empty?
          no_recipients_state
          return
        end

        form(action: disbursements_path, method: "post",
             id:    "disbursement-form",
             class: "flex-1 overflow-y-auto",
             data:  { turbo_frame: "_top", controller: "disbursement" }) do
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
          input(type: "hidden", name: "recipient_name",
                data: { disbursement_target: "recipientName" })

          render UI::Drawer::Section.new(
            title:   "Recipient",
            icon:    :user,
            palette: "brand",
            hint:    "Only active pre-approved recipients are shown.",
            border:  true
          ) do
            select(name: "recipient_id", required: true, class: INPUT_FIELD,
                   data: { disbursement_target: "recipientSelect",
                           action: "change->disbursement#updateRecipientName" }) do
              option(value: "", disabled: true, selected: true) { plain "Select a recipient…" }
              @recipients.each do |r|
                kind_label = r["kind"] == "bank" ? "Bank" : "MoMo"
                option(value: r["id"], data: { name: r["recipient_name"] }) do
                  plain "#{r['recipient_name']} (#{kind_label})"
                  plain " · #{r['label']}" if r["label"].present?
                end
              end
            end
          end

          render UI::Drawer::Section.new(
            title:   "Amount",
            icon:    :credit_card,
            palette: "green",
            hint:    "Enter the amount in GHS to send to this recipient.",
            border:  true
          ) do
            div(class: "relative") do
              span(class: "absolute left-3.5 top-1/2 -translate-y-1/2 px-2 py-0.5 rounded " \
                          "bg-gray-100 #{TYPE_CAPTION} font-semibold pointer-events-none select-none") do
                plain "GHS"
              end
              input(
                type:        "number",
                name:        "amount",
                min:         "0.01",
                step:        "0.01",
                required:    true,
                placeholder: "0.00",
                class:       "#{INPUT_FIELD} !pl-16 font-mono text-[13.5px] tabular-nums"
              )
            end
          end

          render UI::Drawer::Section.new(
            title:   "Description (optional)",
            icon:    :file,
            palette: "amber",
            hint:    "Internal note — not shown to the recipient.",
            border:  false
          ) do
            textarea(
              name:        "description",
              rows:        3,
              placeholder: "e.g. Weekly driver payout — week of Dec 13",
              class:       TEXTAREA_FIELD
            )
          end
        end

        drawer_footer(standalone: standalone)
      end

      def no_recipients_state
        div(class: "flex-1 flex flex-col items-center justify-center gap-4 px-8 py-16 text-center") do
          div(class: "w-12 h-12 rounded-full bg-gray-100 flex items-center justify-center") do
            render UI::Icon.new(:user, class: "w-5 h-5 text-gray-400")
          end
          p(class: TYPE_TITLE) { plain "No active recipients" }
          p(class: TYPE_CAPTION) do
            plain "Add and activate at least one payout recipient before disbursing funds."
          end
          a(href: payout_recipients_path, class: BTN_PRIMARY) { plain "Manage recipients" }
        end
      end

      def drawer_footer(standalone:)
        div(class: "mt-auto flex-shrink-0 sticky bottom-0 z-10 border-t border-gray-100 " \
                   "bg-white px-6 py-4 flex items-center justify-between") do
          if standalone
            a(href: disbursements_path,
              class: "text-[12.5px] text-gray-400 hover:text-gray-700 transition-colors no-underline") do
              plain "Cancel"
            end
          else
            button(type: "button",
                   data: { action: "click->drawer#close" },
                   class: "text-[12.5px] text-gray-400 hover:text-gray-700 transition-colors " \
                          "bg-transparent border-0 cursor-pointer p-0") do
              plain "Cancel"
            end
          end

          if @recipients.any?
            render UI::Button.new(variant: :primary, type: "submit", form: "disbursement-form") do
              render UI::Icon.new(:arrow_up, class: ICON_SM)
              plain "Send funds"
            end
          end
        end
      end
    end
  end
end
