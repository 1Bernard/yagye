# frozen_string_literal: true

module UI
  # Borderless column-definition table with the vanish pattern.
  #
  # Usage:
  #   render UI::Datatable.new(records: @payments, pagy: @pagy) do |t|
  #     t.header do
  #       div { "Section title" }           # left side
  #       form { ... }                      # right side (filters / actions)
  #     end
  #     t.column("Reference") { |r| r.reference }
  #     t.column("Amount", class: "text-right tabular-nums") { |r| r.formatted_amount }
  #     t.column("Status") { |r| render UI::StatusBadge.new(status: r.status) }
  #     t.actions do |r|
  #       a(href: payment_path(r), class: UI::Theme::DROPDOWN_ITEM) { "View" }
  #     end
  #   end
  class Datatable < ApplicationComponent
    include UI::Theme

    # empty_cta: { label: "Create payment link", href: new_payment_link_path }
    # empty_cta: { label: "Add endpoint", href: new_path, turbo_frame: "drawer-frame" }
    # Compat: passing only empty_message uses it as the title (old behaviour).
    # Passing empty_title + empty_message gives the full title + subtitle layout.
    def initialize(records:, selectable: false, pagy: nil,
                   has_more: false, load_more_url: nil,
                   empty_message: nil, empty_title: nil, empty_icon: :layers,
                   empty_cta: nil)
      @records       = records
      @selectable    = selectable
      @pagy          = pagy
      @has_more      = has_more
      @load_more_url = load_more_url
      @empty_message = empty_message
      @empty_title   = empty_title
      @empty_icon    = empty_icon
      @empty_cta     = empty_cta
      @columns          = []
      @actions          = nil
      @header_block     = nil
      @sub_header_block = nil
      @footer_block     = nil
    end

    # TABLE_CARD has overflow-hidden for rounded corners; we swap it for overflow-x-auto +
    # overflow-y-clip. The x-auto enables horizontal scroll; the y-clip suppresses the vertical
    # scrollbar that CSS forces when overflow-x is non-visible (spec: visible → auto coercion),
    # without creating a new scroll container that would trap page-level vertical scrolling.
    SCROLL_CARD = TABLE_CARD.sub("overflow-hidden", "overflow-x-auto overflow-y-clip relative z-0")

    def view_template(&block)
      vanish(&block)

      if @pagy
        div(class: SCROLL_CARD) do
          card_header    if @header_block
          render_sub_header if @sub_header_block
          render_table
          render UI::Pagination.new(pagy: @pagy, class: PAGINATION_TFOOT)
        end
      elsif @has_more && @load_more_url
        div(class: SCROLL_CARD) do
          card_header    if @header_block
          render_sub_header if @sub_header_block
          render_table
          cursor_footer
        end
      elsif @header_block || @sub_header_block
        div(class: SCROLL_CARD) do
          card_header    if @header_block
          render_sub_header if @sub_header_block
          render_table
        end
      else
        div(class: SCROLL_CARD) { render_table }
      end
    end

    def header(&block)
      @header_block = block
      nil
    end

    def sub_header(&block)
      @sub_header_block = block
      nil
    end

    def footer(&block)
      @footer_block = block
      nil
    end

    def column(name, class: nil, &renderer)
      @columns << { name: name, cls: binding.local_variable_get(:class), renderer: renderer }
      nil
    end

    def actions(&renderer)
      @actions = renderer
      nil
    end

    private

    def cursor_footer
      div(class: "#{PAGINATION_TFOOT}") do
        span(class: "text-[12.5px] text-gray-400") do
          plain "Showing #{@records.length} #{"result".pluralize(@records.length)}"
        end
        a(href: @load_more_url,
          class: "inline-flex items-center gap-1.5 px-3 py-1.5 border border-gray-200 rounded-[9px] " \
                 "text-[12.5px] font-medium text-gray-600 hover:border-gray-400 hover:text-gray-800 " \
                 "bg-white transition-colors no-underline") do
          plain "Load more"
          span(class: "text-gray-400") { plain " ›" }
        end
      end
    end

    def card_header
      div(class: "flex items-center justify-between px-5 py-3.5 border-b border-gray-100") do
        @header_block.call
      end
    end

    def render_sub_header
      @sub_header_block.call
    end

    def render_table
      if @records.empty?
        empty_state
      else
        table(class: "min-w-full border-collapse",
              data_controller: (@selectable ? "datatable" : nil)) do
          thead(class: "sticky top-0 z-10") { render_header }
          tbody { render_body }
          tfoot { @footer_block.call } if @footer_block
        end
      end
    end

    def empty_state
      if @empty_title
        title    = @empty_title
        subtitle = @empty_message
      elsif @empty_message
        title    = @empty_message
        subtitle = nil
      else
        title    = "No records yet"
        subtitle = nil
      end

      div(class: "py-16 flex flex-col items-center gap-2") do
        span(class: "w-7 h-7 text-gray-300") do
          render UI::Icon.new(@empty_icon, class: "w-full h-full")
        end
        p(class: "text-[13px] font-medium text-gray-500 mt-1") { plain title }
        if subtitle
          p(class: "#{TYPE_CAPTION} text-center") { plain subtitle }
        end
        if @empty_cta
          cta = @empty_cta
          link_opts = { href: cta[:href], class: "mt-4 #{BTN_PRIMARY}" }
          link_opts[:data] = { turbo_frame: cta[:turbo_frame] } if cta[:turbo_frame]
          a(**link_opts) do
            render UI::Icon.new(cta[:icon], class: ICON_SM) if cta[:icon]
            plain cta[:label]
          end
        end
      end
    end

    def render_header
      tr(class: TABLE_HEADER) do
        if @selectable
          th(class: TABLE_TH) do
            input(type: "checkbox", class: CHECKBOX_INPUT,
                  data: { datatable_target: "selectAll", action: "change->datatable#selectAll" })
          end
        end
        @columns.each_with_index do |col, ci|
          last_before_actions = @actions && ci == @columns.length - 1
          th(class: "#{TABLE_TH} whitespace-nowrap #{col[:cls]} #{last_before_actions ? 'pr-16' : ''}") { plain col[:name] }
        end
        th(class: "#{TABLE_TH} sticky right-0 z-20 w-14") if @actions
      end
    end

    def render_body
      @records.each_with_index do |record, index|
        row_attrs = { class: TABLE_ROW }
        row_attrs[:data] = { datatable_target: "row" } if @selectable

        tr(**row_attrs) do
          if @selectable
            td(class: TABLE_CELL) do
              input(type: "checkbox", class: CHECKBOX_INPUT,
                    data: { action: "change->datatable#rowToggled" })
            end
          end
          @columns.each_with_index do |col, ci|
            last_before_actions = @actions && ci == @columns.length - 1
            td(class: "#{TABLE_CELL} whitespace-nowrap #{col[:cls]} #{last_before_actions ? 'pr-16' : ''}") do
              if col[:renderer]
                result = instance_exec(record, index, &col[:renderer])
                plain result.to_s if result.is_a?(String) || result.is_a?(Numeric)
              end
            end
          end
          action_cell(record) if @actions
        end
      end
    end

    def action_cell(record)
      td(class: "#{TABLE_CELL} text-right pr-5 sticky right-0 bg-white group-hover:bg-gray-50") do
        div(class: "relative inline-block", data_controller: "dropdown") do
          button(type: "button", class: ROWBTN,
                 data: { action: "click->dropdown#toggle" }) do
            render UI::Icon.new(:dots_vertical, class: ICON_SM)
          end
          div(class: "#{DROPDOWN_MENU} top-full mt-1 right-0", data_dropdown_target: "menu") do
            instance_exec(record, &@actions)
          end
        end
      end
    end
  end
end
