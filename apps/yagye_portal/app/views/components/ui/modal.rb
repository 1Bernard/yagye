# frozen_string_literal: true

module UI
  class Modal < ApplicationComponent
    include UI::Theme

    SIZES = {
      xs:   "max-w-sm",
      sm:   "max-w-md",
      md:   "max-w-2xl",
      lg:   "max-w-4xl",
      xl:   "max-w-5xl",
      :"2xl" => "max-w-6xl"
    }.freeze

    # panel_only: true — skips the full-screen overlay, renders the card div only.
    #   Use inside components that supply their own backdrop (KybFeatureGate, LiveModeGate).
    # frame_id / frame_src — render a Turbo Frame inside the panel rather than static content.
    #   Used by Layout::Shell#modal_shell to wire the persistent modal frame.
    # Loaded modal views can opt into a wider panel by wrapping their content in a div
    #   with data-modal-size="lg" (or xs/sm/md/xl/2xl); modal_controller.js reads it.
    def initialize(title: nil, size: :md, panel_only: false, frame_id: nil, frame_src: nil)
      @title      = title
      @size       = size.to_sym
      @panel_only = panel_only
      @frame_id   = frame_id
      @frame_src  = frame_src
    end

    def view_template(&block)
      if @panel_only
        card_div(&block)
      else
        div(class: MODAL_OVERLAY,
            data: { controller: "modal",
                    action: "click->modal#closeOnBackdrop keydown.esc@window->modal#closeOnEscape" }) do
          div(class: "#{MODAL_PANEL_BASE} #{size_class}", data: { modal_target: "panel" }) do
            panel_content(&block)
          end
        end
      end
    end

    private

    def card_div(&block)
      div(class: "bg-white rounded-[20px] #{size_class} w-full",
          style: "box-shadow: 0 20px 60px rgba(0,0,0,0.08), 0 4px 16px rgba(0,0,0,0.04)") do
        yield if block
      end
    end

    def panel_content(&block)
      if @frame_id
        turbo_frame_tag(@frame_id, src: @frame_src,
                        data: { action: "turbo:frame-load->modal#open" })
      elsif @title
        modal_header
        div(class: MODAL_BODY, &block) if block
      else
        yield if block
      end
    end

    def size_class
      SIZES.fetch(@size, SIZES[:md])
    end

    def modal_header
      div(class: MODAL_HEAD) do
        h2(class: TEXT_H2) { plain @title }
        close_btn
      end
    end

    def close_btn
      button(type: "button", class: XBTN, data: { action: "click->modal#close" }) do
        render UI::Icon.new(:x, class: ICON_SM)
      end
    end
  end
end
