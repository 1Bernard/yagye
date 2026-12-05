# frozen_string_literal: true

module Analytics
  class FeeStatementView < ApplicationComponent
    include UI::Theme

    PROVIDER_LABELS = Payment::PROVIDERS.merge(
      "stripe"      => "Stripe",
      "paystack"    => "Paystack",
      "flutterwave" => "Flutterwave"
    ).freeze

    METHOD_TYPE_LABELS = {
      "mobile_money"  => "Mobile Money",
      "card"          => "Card",
      "bank_transfer" => "Bank Transfer"
    }.freeze

    METHOD_TYPE_COLORS = {
      "mobile_money"  => "#3D47F5",
      "card"          => "#8b5cf6",
      "bank_transfer" => "#06b6d4"
    }.freeze

    FALLBACK_CHART_COLORS = %w[#3D47F5 #8b5cf6 #06b6d4 #d97706 #ec4899 #10b981 #f97316].freeze

    CURRENCY_PREFIXES = { "GHS" => "GH₵", "USD" => "$", "EUR" => "€", "GBP" => "£" }.freeze

    def initialize(rows:, total_fees:, from:, to:, currency:, query: nil, has_custom_range: false, internal_staff: false, momo_breakdown: nil)
      @rows             = rows
      @total_fees       = total_fees
      @from             = from
      @to               = to
      @currency         = currency
      @query            = query
      @has_custom_range = has_custom_range
      @internal_staff   = internal_staff
      @momo_breakdown   = momo_breakdown
    end

    def view_template
      render Layout::Shell.new(
        active_nav:  :analytics,
        title:       "Analytics",
        breadcrumbs: [ { label: "Analytics", href: analytics_fee_statement_path }, { label: "Fee Statement" } ]
      ) do
        render UI::PageHeader.new(
          title:    "Analytics",
          subtitle: "Platform fee breakdown, success rates, and channel performance across payment rails."
        )

        analytics_tabs
        summary_band
        chart_section
        momo_breakdown_section
        fees_table
      end
    end

    private

    def analytics_tabs
      q_params = {
        from:     (@from.to_date.iso8601 if @has_custom_range),
        to:       (@to.to_date.iso8601   if @has_custom_range),
        currency: (@currency unless @currency == "GHS")
      }.compact

      render UI::Tabs.new do |t|
        t.tab "Fee Statement",       href: analytics_fee_statement_path(q_params),        active: true
        t.tab "Channel Performance", href: analytics_provider_performance_path(q_params), active: false
      end
    end

    def summary_band
      tx_count    = @rows.sum(&:tx_count)
      gross_total = @rows.sum(&:gross_volume)
      avg_pct     = gross_total > 0 ? (@total_fees.to_f / gross_total * 100).round(2) : 0.0

      fees_label   = @internal_staff ? "Total Fees"       : "Fees Paid"
      fees_sub     = @internal_staff ? "Platform fees collected across all rails" : "Platform fees charged across your payment methods"
      group_label  = @internal_staff ? "Providers"        : "Payment Methods"

      render UI::Grid.new(columns: 3) do
        stat_cell(
          fees_label,
          format_money(@total_fees, currency: @currency),
          sub: gross_total > 0 ? "#{avg_pct}% avg effective rate across all rails" : "No settled volume in this period"
        )
        stat_cell(
          "Transactions",
          number_with_delimiter(tx_count),
          sub: fees_sub
        )
        stat_cell(
          group_label,
          @rows.size.to_s,
          sub: "#{@from.strftime('%-d %b %Y')} – #{@to.strftime('%-d %b %Y')}"
        )
      end
    end

    def row_label(r)
      if @internal_staff
        PROVIDER_LABELS.fetch(r.provider.to_s, r.provider.to_s.humanize)
      else
        METHOD_TYPE_LABELS.fetch(r.provider.to_s, r.provider.to_s.humanize)
      end
    end

    def row_color(r, index = 0)
      if @internal_staff
        Payments::VolumeSummaryQuery::PROVIDER_COLORS.fetch(
          r.provider.to_s,
          FALLBACK_CHART_COLORS[index % FALLBACK_CHART_COLORS.size]
        )
      else
        METHOD_TYPE_COLORS.fetch(r.provider.to_s, FALLBACK_CHART_COLORS[index % FALLBACK_CHART_COLORS.size])
      end
    end

    def chart_section
      return if @rows.empty?

      labels    = @rows.map { |r| row_label(r) }
      fee_data  = @rows.map { |r| (r.total_fees / 100.0).round(2) }
      formatted = @rows.map { |r| format_money(r.total_fees, currency: r.currency) }
      colors    = @rows.each_with_index.map { |r, idx| row_color(r, idx) }
      prefix    = CURRENCY_PREFIXES.fetch(@currency, "")
      h         = bar_height(@rows.size)

      div(class: "grid grid-cols-1 lg:grid-cols-12 gap-4 mb-5") do
        div(class: "lg:col-span-7") do
          chart_card("Fees by channel", "Total platform fees collected per rail") do
            render UI::Chart::Bar.new(
              labels:                  labels,
              data:                    fee_data,
              dataset_label:           "Fees",
              horizontal:              true,
              item_colors:             colors,
              value_prefix:            prefix,
              formatted_data_override: formatted,
              height:                  h
            )
          end
        end

        div(class: "lg:col-span-5") do
          chart_card("Fee distribution", "Share of total platform fees by provider") do
            render UI::Chart::Pie.new(
              labels:          labels,
              data:            fee_data,
              colors:          colors,
              ring:            true,
              center_label:    format_money(@total_fees, currency: @currency),
              center_sublabel: "total fees",
              height:          h
            )
          end
        end
      end
    end

    def chart_card(title, subtitle = nil, &block)
      div(class: "#{SURFACE_CARD} p-5 flex flex-col justify-between h-full") do
        div(class: "mb-3") do
          p(class: TYPE_TITLE) { plain title }
          p(class: "#{TYPE_CAPTION} mt-0.5") { plain subtitle } if subtitle
        end
        block.call
      end
    end

    def momo_breakdown_section
      return if @internal_staff
      return if @momo_breakdown.blank?

      momo_row = @rows.find { |r| r.provider == "mobile_money" }
      return unless momo_row

      provider_colors = Payments::VolumeSummaryQuery::PROVIDER_COLORS

      div(class: "#{SURFACE_CARD} mb-5") do
        div(class: "px-5 pt-4 pb-3 border-b border-gray-100") do
          div(class: "flex items-center gap-2") do
            span(class: "w-2 h-2 rounded-full flex-shrink-0", style: "background:#{METHOD_TYPE_COLORS['mobile_money']}")
            p(class: TYPE_TITLE) { plain "Mobile Money network breakdown" }
          end
          p(class: "#{TYPE_CAPTION} mt-0.5") { plain "Fees and volume split across MNO networks within your Mobile Money total" }
        end

        div(class: "overflow-x-auto") do
          table(class: "w-full text-sm") do
            thead do
              tr(class: "border-b border-gray-100") do
                th(class: "#{TABLE_CELL} text-left font-medium text-gray-500 w-8 text-right") { plain "#" }
                th(class: "#{TABLE_CELL} text-left font-medium text-gray-500") { plain "Network" }
                th(class: "#{TABLE_CELL} text-right font-medium text-gray-500") { plain "Transactions" }
                th(class: "#{TABLE_CELL} text-right font-medium text-gray-500") { plain "Gross volume" }
                th(class: "#{TABLE_CELL} text-right font-medium text-gray-500") { plain "Net payout" }
                th(class: "#{TABLE_CELL} text-right font-medium text-gray-500") { plain "Fees paid" }
                th(class: "#{TABLE_CELL} text-right font-medium text-gray-500") { plain "Fee %" }
                th(class: "#{TABLE_CELL} text-right font-medium text-gray-500") { plain "Share" }
              end
            end
            tbody do
              @momo_breakdown.each_with_index do |r, i|
                label = PROVIDER_LABELS.fetch(r.provider.to_s, r.provider.to_s.humanize)
                color = provider_colors.fetch(r.provider.to_s, FALLBACK_CHART_COLORS[i % FALLBACK_CHART_COLORS.size])
                pct   = r.gross_volume > 0 ? (r.total_fees.to_f / r.gross_volume * 100).round(2) : 0.0
                share = momo_row.total_fees > 0 ? (r.total_fees.to_f / momo_row.total_fees * 100).round(1) : 0.0

                tr(class: "border-b border-gray-50 hover:bg-gray-50/60 transition-colors") do
                  td(class: "#{TABLE_CELL} text-right text-gray-400 tabular-nums") { plain (i + 1).to_s }
                  td(class: TABLE_CELL) do
                    div(class: "flex items-center gap-2.5") do
                      span(class: "w-2 h-2 rounded-full flex-shrink-0", style: "background:#{color}")
                      span(class: TYPE_BODY_MD) { plain label }
                    end
                  end
                  td(class: "#{TABLE_CELL} text-right tabular-nums") { plain number_with_delimiter(r.tx_count) }
                  td(class: "#{TABLE_CELL} text-right tabular-nums") { plain format_money(r.gross_volume, currency: r.currency) }
                  td(class: "#{TABLE_CELL} text-right tabular-nums") { plain format_money(r.net_volume, currency: r.currency) }
                  td(class: "#{TABLE_CELL} text-right font-semibold text-gray-900 tabular-nums") { plain format_money(r.total_fees, currency: r.currency) }
                  td(class: "#{TABLE_CELL} text-right tabular-nums") do
                    span(class: "#{BADGE_XS} #{pct > 2.0 ? STATUS_WARNING : STATUS_NEUTRAL}") { plain "#{pct}%" }
                  end
                  td(class: "#{TABLE_CELL} text-right tabular-nums") do
                    div(class: "flex items-center gap-2 justify-end") do
                      div(class: "w-16 bg-gray-100 rounded-full", style: "height:3px") do
                        div(class: "rounded-full h-full", style: "width:#{[ share, 100 ].min}%;background:#{color}")
                      end
                      span(class: "text-[11px] text-gray-500 tabular-nums") { plain "#{share}%" }
                    end
                  end
                end
              end
            end
          end
        end
      end
    end

    def fees_table
      col_header    = @internal_staff ? "Provider"    : "Payment Method"
      fees_col_hdr  = @internal_staff ? "Yagye fees"  : "Fees paid"

      render UI::Datatable.new(
        records:       @rows,
        empty_title:   "No fee data for this period",
        empty_message: "No paid transactions with fees found for the selected date range.",
        empty_icon:    :tag
      ) do |t|
        t.header { toolbar_content }

        t.column("#", class: "text-gray-400 tabular-nums text-right w-8") do |_, i|
          plain((i + 1).to_s)
        end

        col_hdr_captured   = col_header
        fees_hdr_captured  = fees_col_hdr
        row_label_fn       = method(:row_label)
        row_color_fn       = method(:row_color)

        t.column(col_hdr_captured) do |r, i|
          label = row_label_fn.call(r)
          color = row_color_fn.call(r, i)

          div(class: "flex items-center gap-2.5") do
            span(class: "w-2 h-2 rounded-full flex-shrink-0", style: "background:#{color}")
            span(class: TYPE_BODY_MD) { plain label }
          end
        end

        t.column("Transactions", class: "text-right tabular-nums") do |r|
          plain number_with_delimiter(r.tx_count)
        end

        t.column("Gross volume", class: "text-right tabular-nums") do |r|
          plain format_money(r.gross_volume, currency: r.currency)
        end

        t.column("Net payout", class: "text-right tabular-nums") do |r|
          plain format_money(r.net_volume, currency: r.currency)
        end

        t.column(fees_hdr_captured, class: "text-right font-semibold text-gray-900 tabular-nums") do |r|
          plain format_money(r.total_fees, currency: r.currency)
        end

        t.column("Fee %", class: "text-right tabular-nums") do |r|
          pct = r.gross_volume > 0 ? (r.total_fees.to_f / r.gross_volume * 100).round(2) : 0.0
          span(class: "#{BADGE_XS} #{pct > 2.0 ? STATUS_WARNING : STATUS_NEUTRAL}") do
            plain "#{pct}%"
          end
        end

        if @rows.size > 1
          t.footer { total_row }
        end
      end
    end

    def toolbar_content
      filter_count = [
        (@currency.present? && @currency != "GHS" ? true : nil),
        (@has_custom_range ? true : nil)
      ].compact.count

      form(action: analytics_fee_statement_path, method: "get",
           data: { controller: "filter-form", filter_form_target: "form" }) do
        input(type: "hidden", name: "currency", value: @currency) unless @currency == "GHS"
        if @has_custom_range
          input(type: "hidden", name: "from", value: @from.to_date.iso8601)
          input(type: "hidden", name: "to",   value: @to.to_date.iso8601)
        end
        div(class: FILTER_SEARCH_WRAP) do
          span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
            render UI::Icon.new(:search, class: "w-full h-full")
          end
          input(type: "search", name: "q", value: @query,
                placeholder: "Search provider…",
                class: FILTER_SEARCH_INPUT)
        end
      end

      div(class: "flex items-center gap-2") do
        filter_btn(filter_count)
      end
    end

    def filter_btn(filter_count)
      a(href: filter_analytics_fee_statement_path(
                q:        @query.presence,
                from:     (@from.to_date.iso8601 if @has_custom_range),
                to:       (@to.to_date.iso8601   if @has_custom_range),
                currency: @currency
              ),
        class: "inline-flex items-center gap-[5px] px-3 h-8 border rounded-[9px] " \
               "text-[12.5px] font-medium bg-white cursor-pointer transition-colors no-underline " \
               "#{filter_count > 0 ? 'border-gray-400 text-gray-900' : 'border-gray-200 text-gray-600'} " \
               "hover:border-gray-400",
        data: { turbo_frame: "drawer-frame" }) do
        render UI::Icon.new(:filter, class: "w-3 h-3")
        plain "Filters"
        if filter_count > 0
          span(class: "ml-[2px] inline-flex items-center justify-center w-4 h-4 rounded-full " \
                      "text-white text-[9px] font-bold leading-none",
               style: "background:#{BRAND}") do
            plain filter_count.to_s
          end
        end
      end
    end

    def total_row
      total_gross = @rows.sum(&:gross_volume)
      total_net   = @rows.sum(&:net_volume)
      total_tx    = @rows.sum(&:tx_count)
      total_pct   = total_gross > 0 ? (@total_fees.to_f / total_gross * 100).round(2) : 0.0
      currency    = @rows.first&.currency || @currency

      tr(class: "bg-gray-50/70 border-t border-gray-200") do
        td(class: TABLE_CELL)
        td(class: "#{TABLE_CELL} font-semibold text-gray-900") { plain "Total" }
        td(class: "#{TABLE_CELL} text-right font-semibold text-gray-900 tabular-nums") { plain number_with_delimiter(total_tx) }
        td(class: "#{TABLE_CELL} text-right font-semibold text-gray-900 tabular-nums") { plain format_money(total_gross, currency: currency) }
        td(class: "#{TABLE_CELL} text-right font-semibold text-gray-900 tabular-nums") { plain format_money(total_net, currency: currency) }
        td(class: "#{TABLE_CELL} text-right font-bold text-gray-900 tabular-nums") { plain format_money(@total_fees, currency: currency) }
        td(class: "#{TABLE_CELL} text-right tabular-nums") do
          span(class: "#{BADGE_XS} #{STATUS_NEUTRAL}") { plain "#{total_pct}% avg" }
        end
      end
    end

    def bar_height(n)
      [ n * 44 + 24, 200 ].max
    end
  end
end
