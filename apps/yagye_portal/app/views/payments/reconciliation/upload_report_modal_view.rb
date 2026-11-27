# frozen_string_literal: true

module Payments
  module Reconciliation
    class UploadReportModalView < ApplicationComponent
      include UI::Theme

      PROVIDERS = [
        [ "MTN MoMo",         "mtn_gh"        ],
        [ "Telecel Cash",     "vodafone_gh"   ],
        [ "AirtelTigo Money", "airteltigo_gh" ],
        [ "Simulator",        "simulator"     ]
      ].freeze

      def view_template
        turbo_frame_tag "drawer-frame", class: "flex flex-col h-full w-full overflow-hidden" do
          render UI::Drawer::Header.new(
            title:    "Upload File",
            subtitle: "Import MNO settlement CSV report for automated reconciliation.",
            category: "Reconciliation",
            icon:     :upload,
            palette:  "green"
          )

          form(action: reconciliation_upload_report_path,
               method: "post",
               id: "upload-report-form",
               enctype: "multipart/form-data",
               class: "flex-1 overflow-y-auto",
               data: { controller: "upload-report", turbo_frame: "_top" }) do
            input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
            input(type: "hidden", name: "mode", value: "live")
            input(type: "hidden", name: "currency", value: "GHS")

            div(class: "px-6 py-5 flex flex-col gap-4") do
              # Dashed drag-and-drop upload zone (matches reference image)
              drop_zone

              # Download sample data row
              sample_download_row

              # Dynamic file card list (progress / completed / failed)
              div(class: "flex flex-col gap-3",
                  hidden: true,
                  data: { upload_report_target: "fileList" }) do
                file_item_card
              end

              # Provider & summary section (shown once a file is loaded)
              provider_and_summary_section
            end
          end

          # Sticky bottom action footer (Cancel + green Upload button matching reference)
          div(class: "mt-auto flex-shrink-0 sticky bottom-0 z-10 border-t border-gray-100 bg-white px-6 py-4 flex items-center justify-end gap-2.5") do
            button(type: "button",
                   class: "px-4 py-2 rounded-lg border border-gray-200 bg-white text-[13px] font-medium " \
                          "text-gray-700 hover:bg-gray-50 hover:border-gray-300 transition-colors cursor-pointer",
                   data: { action: "click->drawer#close" }) do
              plain "Cancel"
            end

            button(type: "submit",
                   form: "upload-report-form",
                   disabled: true,
                   class: "px-5 py-2 rounded-lg text-[13px] font-semibold text-white transition-all " \
                          "cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed hover:opacity-95 border-0",
                   style: "background:#16a34a",
                   data: { upload_report_target: "submitBtn" }) do
              plain "Upload"
            end
          end
        end
      end

      private

      def drop_zone
        label(class: "flex flex-col items-center justify-center text-center px-6 py-9 " \
                     "border border-dashed border-gray-300 rounded-xl bg-gray-50/40 " \
                     "hover:border-green-500/60 hover:bg-green-50/20 transition-all cursor-pointer select-none",
              data: {
                upload_report_target: "dropZone",
                action: "dragover->upload-report#dragOver dragenter->upload-report#dragEnter " \
                        "dragleave->upload-report#dragLeave drop->upload-report#drop"
              }) do
          # Circular green upload icon badge
          div(class: "w-9 h-9 rounded-full flex items-center justify-center mb-3",
              style: "background:rgba(22,163,74,0.08);border:1px solid rgba(22,163,74,0.18);color:#16a34a") do
            span(class: "flex w-4 h-4") { render UI::Icon.new(:upload, class: "w-full h-full") }
          end

          p(class: "text-[13.5px] font-medium text-gray-800") do
            plain "Drag and Drop or "
            span(class: "font-semibold underline decoration-green-600/40 underline-offset-2",
                 style: "color:#16a34a") { plain "Browse" }
            plain " to Upload"
          end

          p(class: "text-[12px] text-gray-400 mt-1") do
            plain "Supported formats: csv, xls, xlsx"
          end

          input(type: "file", name: "csv_file", accept: ".csv,text/csv", required: true,
                class: "hidden",
                data: { upload_report_target: "file",
                        action: "change->upload-report#fileChanged" })
        end
      end

      def sample_download_row
        div(class: "flex items-center gap-2") do
          spreadsheet_badge(size: :xs)
          button(type: "button",
                 class: "text-[12.5px] bg-transparent border-0 p-0 cursor-pointer text-left text-gray-500 hover:text-gray-700",
                 data: { action: "click->upload-report#downloadSample" }) do
            span(class: "font-semibold hover:underline", style: "color:#16a34a") { plain "Download" }
            plain " sample data for file upload"
          end
        end
      end

      def file_item_card
        div(class: "rounded-xl border border-gray-200 bg-white px-4 py-3.5 transition-all",
            data: { upload_report_target: "fileCard" }) do
          div(class: "flex items-start gap-3") do
            # Green Excel/CSV spreadsheet icon
            div(class: "mt-0.5 flex-shrink-0") do
              spreadsheet_badge(size: :md)
            end

            # Filename + Date & Size + Status text
            div(class: "flex-1 min-w-0") do
              p(class: "text-[13.5px] font-medium text-gray-900 truncate leading-snug",
                data: { upload_report_target: "fileName" }) { plain "settlement_report.csv" }

              p(class: "text-[11.5px] text-gray-400 mt-0.5 tabular-nums",
                data: { upload_report_target: "fileMeta" }) { plain "Date: —   Size: —" }

              # Status message ("Completed" in green or "Upload Failed — reason" in red)
              p(class: "text-[12px] font-medium mt-1.5",
                hidden: true,
                data: { upload_report_target: "fileStatus" }) { plain "Completed" }
            end

            # Right action icons (Cancel X during progress, Retry + Trash on fail, Trash on completed)
            div(class: "flex items-center gap-1 flex-shrink-0") do
              button(type: "button",
                     hidden: true,
                     title: "Retry validation",
                     class: "w-7 h-7 rounded-lg flex items-center justify-center text-gray-400 " \
                            "hover:text-gray-700 hover:bg-gray-100 transition-colors cursor-pointer bg-transparent border-0",
                     data: { upload_report_target: "retryBtn",
                             action: "click->upload-report#retryFile" }) do
                span(class: "flex w-3.5 h-3.5") { render UI::Icon.new(:refresh, class: "w-full h-full") }
              end

              button(type: "button",
                     title: "Remove file",
                     class: "w-7 h-7 rounded-lg flex items-center justify-center text-gray-400 " \
                            "hover:text-red-600 hover:bg-red-50 transition-colors cursor-pointer bg-transparent border-0",
                     data: { upload_report_target: "removeBtn",
                             action: "click->upload-report#removeFile" }) do
                span(class: "flex w-3.5 h-3.5", data: { upload_report_target: "cancelIcon" }) do
                  render UI::Icon.new(:x, class: "w-full h-full")
                end
                span(class: "hidden w-3.5 h-3.5", data: { upload_report_target: "trashIcon" }) do
                  render UI::Icon.new(:trash, class: "w-full h-full")
                end
              end
            end
          end

          # Progress bar row (shown while parsing/validating)
          div(class: "flex items-center gap-3 mt-3",
              data: { upload_report_target: "progressRow" }) do
            div(class: "flex-1 h-1.5 bg-gray-100 rounded-full overflow-hidden") do
              div(class: "h-full rounded-full transition-all duration-150",
                  style: "width:0%;background:#16a34a",
                  data: { upload_report_target: "progressBar" })
            end
            span(class: "text-[11px] font-medium text-gray-400 tabular-nums w-8 text-right",
                 data: { upload_report_target: "progressPct" }) { plain "0%" }
          end
        end
      end

      def provider_and_summary_section
        div(hidden: true,
            class: "flex flex-col gap-4 pt-2 border-t border-gray-100",
            data: { upload_report_target: "preview" }) do
          # Parsed report metrics strip
          div(class: "grid grid-cols-3 gap-2.5") do
            [ [ "Settlement date", "dateDisplay" ],
              [ "Valid rows",      "lineCount"   ],
              [ "Net total",       "netTotal"    ] ].each do |lbl, target|
              div(class: "bg-gray-50/80 border border-gray-100 rounded-xl px-3.5 py-2.5") do
                p(class: "text-[11px] font-medium text-gray-400") { plain lbl }
                p(class: "text-[13px] font-semibold text-gray-900 mt-0.5 tabular-nums truncate",
                  data: { upload_report_target: target }) { plain "—" }
              end
            end
          end

          # Provider selection
          div do
            label(class: "block text-[11px] font-semibold text-gray-500 uppercase tracking-wider mb-1.5",
                  for: "upload_provider") do
              plain "MNO / Settlement Provider"
            end
            select(id: "upload_provider", name: "provider_code", required: true,
                   class: SELECT_FIELD,
                   data: { upload_report_target: "providerSelect" }) do
              option(value: "") { plain "Select provider…" }
              PROVIDERS.each do |(lbl, val)|
                option(value: val) { plain lbl }
              end
            end
          end
        end
      end

      # Renders the green Excel/CSV spreadsheet icon with an "X" sheet emblem
      def spreadsheet_badge(size: :md)
        if size == :xs
          div(class: "w-4 h-4 rounded-[3px] flex items-center justify-center flex-shrink-0 text-white font-bold text-[8.5px] leading-none select-none",
              style: "background:#16a34a") do
            plain "X"
          end
        else
          div(class: "relative w-9 h-9 rounded-lg flex items-center justify-center flex-shrink-0 select-none",
              style: "background:rgba(22,163,74,0.08);border:1px solid rgba(22,163,74,0.18)") do
            div(class: "w-5 h-5 rounded-[4px] flex items-center justify-center text-white font-extrabold text-[10px] leading-none shadow-2xs",
                style: "background:#16a34a") do
              plain "X"
            end
          end
        end
      end
    end
  end
end
