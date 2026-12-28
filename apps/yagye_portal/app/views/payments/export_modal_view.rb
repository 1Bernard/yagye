# frozen_string_literal: true

module Payments
  class ExportModalView < ApplicationComponent
    include UI::Theme

    # Must stay in sync with ExportJob::COLUMNS + ExportJob::PII_COLUMNS keys.
    ALL_COLUMNS = [
      "Reference", "Date", "Amount (GHS)", "Fee (GHS)", "Net (GHS)",
      "Currency", "Status", "Provider", "Payment Method", "Mode", "Payment ID"
    ].freeze

    PII_COLUMN_KEYS = ["Customer MSISDN", "Customer Email"].freeze

    PRESETS = [
      { value: "today",          label: "Today",
        range: -> { d = Date.current; "#{d.strftime('%b %-d')} only" } },
      { value: "current_month",  label: "Current month",
        range: -> { "#{Date.current.beginning_of_month.strftime('%b %-d')} – today" } },
      { value: "last_7_days",    label: "Last 7 days",
        range: -> { "#{(Date.current - 7).strftime('%b %-d')} – today" } },
      { value: "last_4_weeks",   label: "Last 4 weeks",
        range: -> { "#{(Date.current - 28).strftime('%b %-d')} – today" } },
      { value: "last_month",     label: "Last month",
        range: -> { last = Date.current - 1.month; "#{last.beginning_of_month.strftime('%b %-d')} – #{last.end_of_month.strftime('%b %-d')}" } },
      { value: "current_filter", label: "Use current filter",
        range: -> { nil } },
      { value: "custom",         label: "Custom range",
        range: -> { nil } }
    ].freeze

    def initialize(from: nil, to: nil, date_op: nil, date_last_n: nil, date_last_unit: nil,
                   status: nil, method: nil, provider: nil, currency: nil, risk: nil,
                   amount_min: nil, amount_max: nil, mode: nil, can_view_pii: false)
      @from          = from
      @to            = to
      @date_op       = date_op
      @date_last_n   = date_last_n
      @date_last_unit = date_last_unit
      @status        = status
      @method        = method
      @provider      = provider
      @currency      = currency
      @risk          = risk
      @amount_min    = amount_min
      @amount_max    = amount_max
      @mode          = mode
      @can_view_pii  = can_view_pii
    end

    def view_template
      turbo_frame(id: "modal-frame") do
        div(data: { controller: "export-modal" }) do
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
          h2(class: TEXT_H2) { plain "Export payments" }
          p(class: "#{TYPE_CAPTION} mt-0.5") { plain "Choose a date range and format. We'll notify you when the file is ready." }
        end
        button(type: "button", class: XBTN, data: { action: "click->modal#close" }) do
          render UI::Icon.new(:x, class: ICON_SM)
        end
      end
    end

    def modal_body
      form(id: "export-form",
           action: payments_exports_path,
           method: "post",
           data: { export_modal_target: "form", turbo_frame: "modal-frame" }) do
        div(class: MODAL_BODY) do
          div(class: "flex flex-col gap-6") do
            date_range_section
            columns_section
            format_section
          end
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
          plain "Export"
        end
      end
    end

    def date_range_section
      div do
        p(class: "#{TEXT_LABEL} mb-3") { plain "Date range" }
        div(class: "flex flex-col gap-0 rounded-xl border border-gray-200 overflow-hidden divide-y divide-gray-100") do
          PRESETS.each_with_index do |preset, i|
            preset_row(preset, i)
          end
        end
        custom_date_inputs
      end
    end

    def preset_row(preset, index)
      default_preset = has_active_filter? ? "current_filter" : "last_7_days"
      checked = default_preset == preset[:value]

      label(class: "flex items-center justify-between gap-3 px-4 py-3 cursor-pointer hover:bg-gray-50 transition-colors",
            data: { action: "change->export-modal#presetChanged", export_modal_target: preset[:value] == "custom" ? "customLabel" : nil }.compact) do
        div(class: "flex items-center gap-3") do
          input(type: "radio", name: "export[date_preset]", value: preset[:value],
                id: "preset_#{preset[:value]}",
                checked: checked || nil,
                class: "h-4 w-4 border-gray-300 text-[#3D47F5] focus:ring-[#3D47F5]",
                data: { action: "change->export-modal#presetChanged" })
          span(class: "text-[13px] font-medium text-gray-800") { plain preset[:label] }
        end
        range_text = preset[:range].call
        if range_text
          span(class: "text-[12px] text-gray-400 tabular-nums") { plain range_text }
        end
      end
    end

    def custom_date_inputs
      div(class: "mt-3 hidden",
          data: { export_modal_target: "customFields" }) do
        div(class: "grid grid-cols-2 gap-3") do
          div do
            label(class: "#{TEXT_LABEL} block mb-1.5", for: "export_from") { plain "From" }
            input(id: "export_from", type: "date", name: "export[from]",
                  value: @from || "",
                  disabled: true,
                  class: INPUT_FIELD,
                  data: { export_modal_target: "customFromInput" })
          end
          div do
            label(class: "#{TEXT_LABEL} block mb-1.5", for: "export_to") { plain "To" }
            input(id: "export_to", type: "date", name: "export[to]",
                  value: @to || "",
                  disabled: true,
                  class: INPUT_FIELD,
                  data: { export_modal_target: "customToInput" })
          end
        end
      end
    end

    def columns_section
      visible = ALL_COLUMNS + (@can_view_pii ? PII_COLUMN_KEYS : [])
      count   = visible.size

      div(data: { controller: "export-columns" }) do
        p(class: "#{TEXT_LABEL} mb-3") { plain "Columns" }

        details(open: true, class: "group border border-gray-100 rounded-xl overflow-hidden") do
          summary(class: "flex items-center justify-between gap-3 px-4 py-3 cursor-pointer " \
                         "hover:bg-gray-50 transition-colors list-none [&::-webkit-details-marker]:hidden") do
            div(class: "flex items-center gap-2") do
              span(class: "text-[13px] font-semibold text-gray-800") { plain "Default (#{count})" }
              span(class: "text-[12px] text-gray-400",
                   data: { export_columns_target: "counter" }) do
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
              visible.each do |col|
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

    def format_section
      div do
        p(class: "#{TEXT_LABEL} mb-3") { plain "Format" }
        div(class: "grid grid-cols-2 gap-2") do
          format_option("csv",  "CSV",   "Best for large datasets and accounting software imports.")
          format_option("xlsx", "Excel", "Formatted spreadsheet, up to 50,000 rows.")
        end
      end
    end

    def format_option(value, label, description)
      div do
        input(type: "radio", name: "export[format]", value: value, id: "format_#{value}",
              checked: (value == "csv") || nil,
              class: "peer sr-only")
        label(for: "format_#{value}",
              class: "block cursor-pointer border border-gray-100 rounded-xl px-4 py-3.5 h-full " \
                     "hover:border-gray-200 peer-checked:border-[#3D47F5] peer-checked:bg-[#3D47F5]/[0.03] " \
                     "transition-colors") do
          p(class: "text-[13px] font-semibold text-gray-800 leading-tight") { plain label }
          p(class: "text-[11.5px] text-gray-400 mt-1 leading-snug") { plain description }
        end
      end
    end

    def authenticity_token_field
      input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
    end

    def filter_hidden_fields
      { mode: @mode, status: @status, method: @method, provider: @provider, currency: @currency,
        risk: @risk, amount_min: @amount_min, amount_max: @amount_max,
        from: @from, to: @to }.each do |key, val|
        next if val.blank?
        input(type: "hidden", name: key.to_s, value: val)
      end
    end

    def has_active_filter?
      [@from, @to, @date_op, @date_last_n, @status, @method, @provider,
       @currency, @risk, @amount_min, @amount_max].any?(&:present?)
    end
  end
end
