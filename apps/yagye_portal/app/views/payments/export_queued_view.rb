# frozen_string_literal: true

module Payments
  class ExportQueuedView < ApplicationComponent
    include UI::Theme

    def initialize(export:)
      @export = export
    end

    def view_template
      turbo_frame(id: "modal-frame") do
        raw safe(turbo_stream_from("export_#{@export.id}"))

        div(id: "export-status-#{@export.id}") do
          div(class: MODAL_HEAD) do
            h2(class: TEXT_H2) { plain "Export queued" }
            button(type: "button", class: XBTN, data: { action: "click->modal#close" }) do
              render UI::Icon.new(:x, class: ICON_SM)
            end
          end

          div(class: MODAL_BODY) do
            div(class: "flex flex-col items-center text-center gap-4 py-6") do
              div(class: "w-12 h-12 rounded-full bg-blue-50 flex items-center justify-center") do
                render UI::Icon.new(:clock, class: "w-6 h-6 text-[#3D47F5]")
              end
              div do
                p(class: "text-[14px] font-semibold text-gray-900") { plain "Preparing your #{@export.format.upcase} export" }
                p(class: "#{TYPE_CAPTION} mt-1 max-w-xs") do
                  plain "We're generating your file in the background. You'll get a notification with a download link when it's ready — usually within a minute."
                end
              end
            end
          end

          div(class: MODAL_FOOT) do
            render UI::Button.new(variant: :secondary, type: "button",
                                   data: { action: "click->modal#close" }) { plain "Close" }
          end
        end
      end
    end
  end
end
