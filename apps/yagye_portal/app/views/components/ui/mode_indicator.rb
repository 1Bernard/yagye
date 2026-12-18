# frozen_string_literal: true

module UI
  class ModeIndicator < ApplicationComponent
    include UI::Theme

    OPTIONS = [
      ["Live",       "live",       GREEN],
      ["Simulation", "simulation", AMBER],
      ["All modes",  "all",        nil]
    ].freeze

    def initialize(active:, href_for:)
      @active   = active.to_s
      @href_for = href_for
    end

    def view_template
      div(class: "inline-flex items-center bg-gray-100 p-[3px] rounded-[10px] gap-[2px]") do
        OPTIONS.each do |(label, val, dot_color)|
          is_active = @active == val
          cls  = "inline-flex items-center gap-1.5 px-3 h-7 rounded-[8px] text-[12px] font-semibold no-underline transition-all "
          cls += is_active ? "bg-white text-gray-900 shadow-sm" : "text-gray-500 hover:text-gray-800"
          a(href: @href_for.call(val), class: cls) do
            span(style: "width:6px;height:6px;border-radius:50%;background:#{dot_color};flex-shrink:0") if dot_color
            plain label
          end
        end
      end
    end
  end
end
