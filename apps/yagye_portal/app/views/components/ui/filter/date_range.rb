# frozen_string_literal: true

module UI
  module Filter
    # Stripe-style date range picker.
    # Renders a compact trigger button; clicking it opens a fixed-positioned
    # popover card with a static preset list (left) and inline calendar (right).
    # Apply/Clear in the popover footer submit the nearest <form>.
    class DateRange < ApplicationComponent
      include UI::Theme

      PRESETS = [
        [ "Today",           "today"           ],
        [ "Last 7 days",     "7d"              ],
        [ "Last 4 weeks",    "4w"              ],
        [ "Month to date",   "month_to_date"   ],
        [ "Quarter to date", "quarter_to_date" ],
        [ "All time",        "all_time"        ]
      ].freeze

      # trigger_variant: :filter (default, bordered pill) or :tab (plain text, matches period tabs)
      # trigger_label:   override the default "All time" placeholder
      def initialize(from: nil, to: nil, from_name: "from", to_name: "to",
                     show_presets: true, trigger_variant: :filter, trigger_label: nil,
                     active: false)
        @from             = from
        @to               = to
        @from_name        = from_name
        @to_name          = to_name
        @show_presets     = show_presets
        @trigger_variant  = trigger_variant
        @trigger_label    = trigger_label || "All time"
        @active           = active
      end

      def view_template
        div(data: { controller: "date-preset" }) do
          # ── Trigger button ─────────────────────────────────────────────
          if @trigger_variant == :tab
            tab_trigger
          else
            filter_trigger
          end

          # ── Popover panel (position: fixed, shown by JS) ───────────────
          div(data: { date_preset_target: "panel" },
              class: "hidden fixed z-[200] bg-white border border-gray-200/80 " \
                     "rounded-2xl shadow-2xl shadow-black/10 overflow-hidden",
              style: "min-width: 420px") do

            div(class: "flex p-4 gap-0") do
              # Left: preset list (only when show_presets)
              if @show_presets
                div(class: "w-[120px] shrink-0 flex flex-col gap-0.5 pr-4 mr-4 border-r border-gray-100") do
                  PRESETS.each do |(label_text, key)|
                    button(type: "button",
                           class: "w-full text-left px-2.5 py-1.5 text-[12px] rounded-lg " \
                                  "text-gray-500 font-medium transition-colors cursor-pointer",
                           data: { date_preset_target:  "preset",
                                   preset:              key,
                                   action:              "click->date-preset#selectPreset" }) do
                      plain label_text
                    end
                  end
                end
              end

              # Right: calendar
              div(class: "flex-1 min-w-0 flex flex-col gap-2") do
                # Month navigation
                div(class: "flex items-center justify-between mb-1") do
                  button(type: "button",
                         class: "w-6 h-6 flex items-center justify-center rounded-md " \
                                "text-gray-400 hover:text-gray-700 hover:bg-gray-100 " \
                                "transition-colors cursor-pointer text-sm",
                         data: { action: "click->date-preset#prevMonth" }) { plain "‹" }
                  span(class: "text-[12px] font-semibold text-gray-700 select-none",
                       data: { date_preset_target: "monthLabel" }) {}
                  button(type: "button",
                         class: "w-6 h-6 flex items-center justify-center rounded-md " \
                                "text-gray-400 hover:text-gray-700 hover:bg-gray-100 " \
                                "transition-colors cursor-pointer text-sm",
                         data: { action: "click->date-preset#nextMonth" }) { plain "›" }
                end

                # Calendar grid (populated by JS)
                div(data: { date_preset_target: "calendar" }, class: "select-none") {}
              end
            end

            # Popover footer: range summary + Clear / Apply
            div(class: "flex items-center justify-between px-4 py-2.5 border-t border-gray-100 bg-gray-50/50") do
              p(class: "text-[11px] text-gray-400 leading-none",
                data: { date_preset_target: "rangeDisplay" }) {}

              div(class: "flex items-center gap-2") do
                button(type: "button",
                       class: "px-3 h-7 text-[11.5px] font-medium text-gray-500 " \
                              "hover:text-gray-700 rounded-lg hover:bg-gray-100 " \
                              "transition-colors cursor-pointer",
                       data: { action: "click->date-preset#clearDates" }) { plain "Clear" }
                button(type: "button",
                       class: "px-3 h-7 text-[11.5px] font-semibold text-white " \
                              "bg-indigo-600 hover:bg-indigo-700 rounded-lg " \
                              "transition-colors cursor-pointer",
                       data: { action: "click->date-preset#applyDates" }) { plain "Apply" }
              end
            end
          end

          # Hidden inputs — JS writes values; Apply submits the nearest form
          input(type: "hidden", name: @from_name, value: @from,
                data: { date_preset_target: "from" })
          input(type: "hidden", name: @to_name, value: @to,
                data: { date_preset_target: "to" })
        end
      end

      private

      def filter_trigger
        button(type: "button",
               class: "flex items-center gap-2 w-full px-3 h-9 text-[12px] font-medium " \
                      "text-gray-600 bg-white border border-gray-200 rounded-xl " \
                      "hover:border-gray-300 hover:text-gray-800 transition-colors cursor-pointer",
               data: { date_preset_target: "trigger",
                       action: "click->date-preset#toggle" }) do
          svg(xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 16 16", fill: "currentColor",
              class: "w-3.5 h-3.5 text-gray-400 shrink-0") do |s|
            s.path(fill_rule: "evenodd",
                   d: "M4 1.75a.75.75 0 0 1 1.5 0V3h5V1.75a.75.75 0 0 1 1.5 0V3A2.5 2.5 0 0 1 14.5 5.5v6A2.5 2.5 0 0 1 12 14H4A2.5 2.5 0 0 1 1.5 11.5v-6A2.5 2.5 0 0 1 4 3V1.75ZM4.5 6a.5.5 0 0 0 0 1h7a.5.5 0 0 0 0-1h-7Z",
                   clip_rule: "evenodd")
          end
          span(data: { date_preset_target: "triggerLabel" }) { plain @trigger_label }
          span(class: "ml-auto text-gray-300 text-[10px]") { plain "▾" }
        end
      end

      def tab_trigger
        active_cls = @active \
          ? "bg-white text-gray-900 shadow-sm" \
          : "text-gray-500 hover:text-gray-700"
        button(type: "button",
               class: "px-3 py-[5px] rounded-md text-[11.5px] font-semibold " \
                      "transition-colors cursor-pointer #{active_cls}",
               data: { date_preset_target: "trigger",
                       action:             "click->date-preset#toggle",
                       default_label:      @trigger_label }) do
          span(data: { date_preset_target: "triggerLabel" }) { plain @trigger_label }
        end
      end
    end
  end
end
