# frozen_string_literal: true

module UI
  # Styled toggle switch backed by a native checkbox.
  # Brand-coloured when checked, gray when unchecked.
  #
  #   render UI::Toggle.new(name: "notifications[email]", checked: true)
  class Toggle < ApplicationComponent
    include UI::Theme

    def initialize(name:, checked: false, disabled: false, href: nil, include_hidden: false, **attrs)
      @name           = name
      @checked        = checked
      @disabled       = disabled
      @href           = href
      @include_hidden = include_hidden
      @attrs          = attrs
    end

    def view_template
      bg      = @checked ? BRAND : BORDER_MED
      wrapper = "relative block #{'opacity-50 pointer-events-none' if @disabled}"

      if @href
        a(href: @href, class: "#{wrapper} cursor-pointer", **@attrs) { track(bg) }
      else
        label(class: "#{wrapper} cursor-pointer",
              data: { controller: "toggle", toggle_on_value: BRAND, toggle_off_value: BORDER_MED },
              **@attrs) do
          input(type: "hidden", name: @name, value: "0") if @include_hidden
          input(type: "checkbox", name: @name, value: "1", class: "sr-only",
                checked: @checked, disabled: @disabled)
          track(bg)
        end
      end
    end

    private

    def track(bg)
      div(class: "w-9 h-5 rounded-full relative transition-[background] duration-150",
          style: "background:#{bg}",
          data: { toggle_target: "track" }) do
        div(class: "absolute top-[2px] w-4 h-4 rounded-full bg-white shadow-sm transition-[left] duration-150",
            style: "left:#{@checked ? '18px' : '2px'}",
            data: { toggle_target: "knob" })
      end
    end
  end
end
