# frozen_string_literal: true

module Payments
  module Reconciliation
    class ExportReadyView < ApplicationComponent
      include UI::Theme

      def initialize(export:)
        @export = export
      end

      def view_template
        div(id: "export-status-#{@export.id}") do
          div(class: MODAL_HEAD) do
            h2(class: TEXT_H2) { plain "Export ready" }
            button(type: "button", class: XBTN, data: { action: "click->modal#close" }) do
              render UI::Icon.new(:x, class: ICON_SM)
            end
          end

          div(class: MODAL_BODY) do
            div(class: "flex flex-col items-center text-center gap-4 py-6") do
              div(class: "w-12 h-12 rounded-full bg-green-50 flex items-center justify-center") do
                render UI::Icon.new(:check_circle, class: "w-6 h-6 text-green-600")
              end
              div do
                p(class: "text-[14px] font-semibold text-gray-900") { plain "Your file is ready" }
                p(class: "#{TYPE_CAPTION} mt-1") { plain "#{@export.row_count} rows · #{@export.format.upcase}" }
              end
            end
          end

          div(class: MODAL_FOOT) do
            render UI::Button.new(variant: :secondary, type: "button",
                                   data: { action: "click->modal#close" }) { plain "Close" }
            a(href: "/reconciliation/exports/#{@export.id}/download",
              data: { turbo: "false" },
              class: "#{BTN_PRIMARY} inline-flex items-center gap-2 px-5 py-2.5 text-sm no-underline") do
              render UI::Icon.new(:download, class: ICON_SM)
              plain "Download"
            end
          end
        end
      end
    end
  end
end
