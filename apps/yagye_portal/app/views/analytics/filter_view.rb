# frozen_string_literal: true

module Analytics
  class FilterView < ApplicationComponent
    include UI::Theme

    CURRENCIES = [
      [ "GHS — Ghanaian Cedi",   "GHS" ],
      [ "USD — US Dollar",       "USD" ],
      [ "EUR — Euro",            "EUR" ],
      [ "GBP — British Pound",   "GBP" ]
    ].freeze

    def initialize(action_url:, category:, from: nil, to: nil, currency: "GHS", query: nil)
      @action_url = action_url
      @category   = category
      @from       = from
      @to         = to
      @currency   = currency.presence || "GHS"
      @query      = query
    end

    def view_template
      turbo_frame_tag "drawer-frame", class: "flex flex-col h-full overflow-hidden" do
        render UI::Drawer::Header.new(
          title:        "Filter #{@category.downcase}",
          subtitle:     "Narrow by currency or reporting date range.",
          category:     @category,
          icon:         :filter,
          palette:      "brand",
          active_count: active_count
        )

        form(action: @action_url, method: "get",
             id: "analytics-filter-form",
             class: "flex-1 overflow-y-auto") do
          input(type: "hidden", name: "q", value: @query) if @query.present?

          render UI::Drawer::Section.new(title: "Currency", icon: :globe, palette: "brand", border: true) do
            render UI::Filter::ChipGroup.new(
              name:     "currency",
              options:  CURRENCIES,
              selected: @currency
            )
          end

          render UI::Drawer::Section.new(title: "Date range", icon: :calendar, palette: "amber", border: false) do
            render UI::Filter::DateRange.new(from: @from, to: @to)
          end
        end

        render UI::Drawer::Footer.new(
          clear_url:   "#{@action_url}#{@query.present? ? "?q=#{CGI.escape(@query)}" : ''}",
          apply_label: active_count > 0 ? "Apply filters (#{active_count})" : "Apply filters",
          form:        "analytics-filter-form"
        )
      end
    end

    private

    def active_count
      [
        (@currency.present? && @currency != "GHS" ? true : nil),
        (@from.presence || @to.presence)
      ].compact.count
    end
  end
end
