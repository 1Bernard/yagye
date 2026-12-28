# frozen_string_literal: true

module Payments
  module Customers
    class ExportModalView < ApplicationComponent
      include UI::Theme

      ALL_COLUMNS = [
        "Ref / ID", "Name", "Email", "KYC Tier", "First seen via", "Registered"
      ].freeze

      def initialize(via: nil, kyc_tier: nil, query: nil)
        @via      = via
        @kyc_tier = kyc_tier
        @query    = query
      end

      def view_template
        turbo_frame(id: "modal-frame") do
          div(data: { controller: "export-columns" }) do
            modal_head
            modal_body
            modal_foot
          end
        end
      end

      private

      def modal_head
        div(class: MODAL_HEAD) do
          div do
            h2(class: TEXT_H2) { plain "Export customers" }
            p(class: "#{TYPE_CAPTION} mt-0.5") { plain "Download a CSV of your filtered customer list." }
          end
          button(type: "button", class: XBTN, data: { action: "click->modal#close" }) do
            render UI::Icon.new(:x, class: ICON_SM)
          end
        end
      end

      def modal_body
        form(id: "export-form",
             action: customers_exports_create_path,
             method: "post",
             data: { turbo_frame: "modal-frame" }) do
          div(class: MODAL_BODY) do
            columns_section
          end
          authenticity_token_field
          filter_hidden_fields
        end
      end

      def modal_foot
        div(class: MODAL_FOOT) do
          render UI::Button.new(variant: :secondary, type: "button",
                                 data: { action: "click->modal#close" }) { plain "Cancel" }
          button(type: "submit", form: "export-form",
                 class: "#{BTN_PRIMARY} inline-flex items-center gap-2 px-5 py-2.5 text-sm") do
            render UI::Icon.new(:download, class: ICON_SM)
            plain "Export CSV"
          end
        end
      end

      def columns_section
        count = ALL_COLUMNS.size
        div do
          p(class: "#{TEXT_LABEL} mb-3") { plain "Columns" }
          details(open: true, class: "group border border-gray-100 rounded-xl overflow-hidden") do
            summary(class: "flex items-center justify-between gap-3 px-4 py-3 cursor-pointer " \
                           "hover:bg-gray-50 transition-colors list-none [&::-webkit-details-marker]:hidden") do
              div(class: "flex items-center gap-2") do
                span(class: "text-[13px] font-semibold text-gray-800") { plain "Default (#{count})" }
                span(class: "text-[12px] text-gray-400", data: { export_columns_target: "counter" }) do
                  plain "· #{count} selected"
                end
              end
              raw safe('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20" fill="currentColor" ' \
                       'class="w-4 h-4 text-gray-400 transition-transform group-open:rotate-180 flex-shrink-0">' \
                       '<path fill-rule="evenodd" clip-rule="evenodd" ' \
                       'd="M5.22 8.22a.75.75 0 0 1 1.06 0L10 11.94l3.72-3.72a.75.75 0 1 1 1.06 1.06l-4.25 4.25a.75.75 0 0 1-1.06 0L5.22 9.28a.75.75 0 0 1 0-1.06Z"/>' \
                       '</svg>')
            end
            div(class: "border-t border-gray-100 px-4 pt-3 pb-3") do
              div(class: "flex justify-end mb-2.5") do
                button(type: "button",
                       class: "text-[11.5px] text-indigo-500 hover:text-indigo-700 font-medium " \
                              "bg-transparent border-0 cursor-pointer p-0 transition-colors",
                       data: { action: "click->export-columns#toggleAll",
                               export_columns_target: "toggleBtn" }) { plain "Deselect all" }
              end
              div(class: "grid grid-cols-2 gap-x-4 gap-y-2") do
                ALL_COLUMNS.each do |col|
                  label(class: "flex items-center gap-2 cursor-pointer") do
                    input(type: "checkbox", name: "export[columns][]", value: col,
                          checked: true,
                          class: "h-3.5 w-3.5 rounded border-gray-300 text-[#3D47F5] focus:ring-[#3D47F5]",
                          data: { export_columns_target: "checkbox",
                                  action: "change->export-columns#updateCount" })
                    span(class: "text-[12px] text-gray-700 leading-tight") { plain col }
                  end
                end
              end
            end
          end
        end
      end

      def authenticity_token_field
        input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
      end

      def filter_hidden_fields
        input(type: "hidden", name: "via",      value: @via)      if @via.present?
        input(type: "hidden", name: "kyc_tier", value: @kyc_tier) if @kyc_tier.present?
        input(type: "hidden", name: "q",        value: @query)    if @query.present?
      end
    end
  end
end
