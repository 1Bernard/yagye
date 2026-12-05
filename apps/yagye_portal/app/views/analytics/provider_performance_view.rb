# frozen_string_literal: true

module Analytics
  class ProviderPerformanceView < ApplicationComponent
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

    def initialize(rows:, from:, to:, currency:, query: nil, has_custom_range: false, internal_staff: false, momo_breakdown: nil)
      @rows             = rows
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
        breadcrumbs: [ { label: "Analytics", href: analytics_fee_statement_path }, { label: "Channel Performance" } ]
      ) do
        render UI::PageHeader.new(
          title:    "Analytics",
          subtitle: "Platform fee breakdown, success rates, and channel performance across payment rails."
        )

        analytics_tabs
        summary_band
        chart_section
        momo_breakdown_section
        performance_table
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
        t.tab "Fee Statement",       href: analytics_fee_statement_path(q_params),        active: false
        t.tab "Channel Performance", href: analytics_provider_performance_path(q_params), active: true
      end
    end

    def summary_band
      total_volume    = @rows.sum(&:gross_volume)
      total_tx        = @rows.sum(&:terminal_count)
      total_succeeded = @rows.sum(&:succeeded_count)
      overall_rate    = total_tx > 0 ? (total_succeeded.to_f / total_tx * 100).round(1) : 0.0

      render UI::Grid.new(columns: 3) do
        stat_cell(
          "Total Volume",
          format_money(total_volume, currency: @currency),
          sub: "Cleared gross volume across all channels"
        )
        stat_cell(
          "Overall Success Rate",
          "#{overall_rate}%",
          sub: total_tx > 0 ? "#{number_with_delimiter(total_succeeded)} of #{number_with_delimiter(total_tx)} terminal payments succeeded" : "No terminal transactions yet"
        )
        stat_cell(
          @internal_staff ? "Channels Tracked" : "Payment Methods",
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
      rates     = @rows.map(&:success_rate)
      colors    = @rows.each_with_index.map { |r, idx| row_color(r, idx) }
      formatted = @rows.map { |r| "#{r.success_rate}% (#{r.succeeded_count}/#{r.terminal_count})" }
      h         = bar_height(@rows.size)

      chart_subtitle = @internal_staff ? "Completion rate across terminal transactions per provider" : "Completion rate across terminal transactions per payment method"

      div(class: "mb-5") do
        chart_card("Success rate by channel", chart_subtitle) do
          render UI::Chart::Bar.new(
            labels:                  labels,
            data:                    rates,
            dataset_label:           "Success rate",
            horizontal:              true,
            item_colors:             colors,
            value_suffix:            "%",
            formatted_data_override: formatted,
            height:                  h
          )
        end
      end
    end

    def chart_card(title, subtitle = nil, &block)
      div(class: "#{SURFACE_CARD} p-5 flex flex-col justify-between") do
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
          p(class: "#{TYPE_CAPTION} mt-0.5") { plain "Success rate and volume per MNO network within your Mobile Money total" }
        end

        div(class: "overflow-x-auto") do
          table(class: "w-full text-sm") do
            thead do
              tr(class: "border-b border-gray-100") do
                th(class: "#{TABLE_CELL} text-left font-medium text-gray-500 w-8 text-right") { plain "#" }
                th(class: "#{TABLE_CELL} text-left font-medium text-gray-500") { plain "Network" }
                th(class: "#{TABLE_CELL} text-right font-medium text-gray-500") { plain "Success rate" }
                th(class: "#{TABLE_CELL} text-right font-medium text-gray-500") { plain "Succeeded" }
                th(class: "#{TABLE_CELL} text-right font-medium text-gray-500") { plain "Failed" }
                th(class: "#{TABLE_CELL} text-right font-medium text-gray-500") { plain "Volume" }
                th(class: "#{TABLE_CELL} text-right font-medium text-gray-500") { plain "Avg latency" }
                th(class: "#{TABLE_CELL} text-right font-medium text-gray-500") { plain "Fees paid" }
              end
            end
            tbody do
              @momo_breakdown.each_with_index do |r, i|
                label      = PROVIDER_LABELS.fetch(r.provider.to_s, r.provider.to_s.humanize)
                color      = provider_colors.fetch(r.provider.to_s, FALLBACK_CHART_COLORS[i % FALLBACK_CHART_COLORS.size])
                rate       = r.success_rate
                rate_badge = rate >= 90 ? STATUS_SUCCESS : (rate >= 70 ? STATUS_WARNING : STATUS_FAILED)
                bar_color  = rate >= 90 ? GREEN : (rate >= 70 ? AMBER : RED)
                secs       = r.avg_latency_secs.to_i
                latency    = secs <= 0 ? "—" : (secs < 60 ? "#{secs}s" : "#{(secs / 60.0).round(1)}m")

                tr(class: "border-b border-gray-50 hover:bg-gray-50/60 transition-colors") do
                  td(class: "#{TABLE_CELL} text-right text-gray-400 tabular-nums") { plain (i + 1).to_s }
                  td(class: TABLE_CELL) do
                    div(class: "flex items-center gap-2.5") do
                      span(class: "w-2 h-2 rounded-full flex-shrink-0", style: "background:#{color}")
                      span(class: TYPE_BODY_MD) { plain label }
                    end
                  end
                  td(class: "#{TABLE_CELL} text-right") do
                    div(class: "flex items-center gap-2 justify-end") do
                      div(class: "w-16 bg-gray-100 rounded-full", style: "height:4px") do
                        div(class: "rounded-full h-full", style: "width:#{[ rate, 100 ].min}%;background:#{bar_color}")
                      end
                      span(class: "#{BADGE_XS} #{rate_badge} tabular-nums") { plain "#{rate}%" }
                    end
                  end
                  td(class: "#{TABLE_CELL} text-right tabular-nums text-gray-700 font-medium") { plain number_with_delimiter(r.succeeded_count) }
                  td(class: "#{TABLE_CELL} text-right tabular-nums") do
                    cls = r.failed_count.positive? ? "text-red-600 font-medium" : "text-gray-400"
                    span(class: cls) { plain number_with_delimiter(r.failed_count) }
                  end
                  td(class: "#{TABLE_CELL} text-right tabular-nums font-medium text-gray-900") { plain format_money(r.gross_volume, currency: r.currency) }
                  td(class: "#{TABLE_CELL} text-right tabular-nums text-gray-500") { plain latency }
                  td(class: "#{TABLE_CELL} text-right tabular-nums") { plain r.total_fees > 0 ? format_money(r.total_fees, currency: r.currency) : "—" }
                end
              end
            end
          end
        end
      end
    end

    def performance_table
      col_header = @internal_staff ? "Channel" : "Payment Method"

      render UI::Datatable.new(
        records:       @rows,
        empty_title:   "No performance data for this period",
        empty_message: "No terminal payments found for the selected date range and currency.",
        empty_icon:    :layers
      ) do |t|
        t.header { toolbar_content }

        t.column("#", class: "text-gray-400 tabular-nums text-right w-8") do |_, i|
          plain((i + 1).to_s)
        end

        col_hdr_captured = col_header
        row_label_fn     = method(:row_label)
        row_color_fn     = method(:row_color)

        t.column(col_hdr_captured) do |r, i|
          label = row_label_fn.call(r)
          color = row_color_fn.call(r, i)

          div(class: "flex items-center gap-2.5") do
            span(class: "w-2 h-2 rounded-full flex-shrink-0", style: "background:#{color}")
            span(class: TYPE_BODY_MD) { plain label }
          end
        end

        t.column("Success rate", class: "text-right") do |r|
          rate       = r.success_rate
          rate_badge = rate >= 90 ? STATUS_SUCCESS : (rate >= 70 ? STATUS_WARNING : STATUS_FAILED)
          bar_color  = rate >= 90 ? GREEN : (rate >= 70 ? AMBER : RED)

          div(class: "flex items-center gap-2 justify-end") do
            div(class: "w-20 bg-gray-100 rounded-full", style: "height:4px") do
              div(class: "rounded-full h-full",
                  style: "width:#{[ rate, 100 ].min}%;background:#{bar_color}")
            end
            span(class: "#{BADGE_XS} #{rate_badge} tabular-nums") { plain "#{rate}%" }
          end
        end

        t.column("Succeeded", class: "text-right tabular-nums text-gray-700 font-medium") do |r|
          plain number_with_delimiter(r.succeeded_count)
        end

        t.column("Failed", class: "text-right tabular-nums") do |r|
          cls = r.failed_count.positive? ? "text-red-600 font-medium" : "text-gray-400"
          span(class: cls) { plain number_with_delimiter(r.failed_count) }
        end

        t.column("Volume", class: "text-right tabular-nums font-medium text-gray-900") do |r|
          plain format_money(r.gross_volume, currency: r.currency)
        end

        t.column("Avg latency", class: "text-right tabular-nums text-gray-500") do |r|
          secs = r.avg_latency_secs
          latency_str = if secs.nil? || secs <= 0
            "—"
          elsif secs < 60
            "#{secs}s"
          else
            "#{(secs / 60.0).round(1)}m"
          end
          plain latency_str
        end

        t.column("Fees paid", class: "text-right tabular-nums") do |r|
          plain r.total_fees > 0 ? format_money(r.total_fees, currency: r.currency) : "—"
        end
      end
    end

    def toolbar_content
      filter_count = [
        (@currency.present? && @currency != "GHS" ? true : nil),
        (@has_custom_range ? true : nil)
      ].compact.count

      form(action: analytics_provider_performance_path, method: "get",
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
                placeholder: "Search channel…",
                class: FILTER_SEARCH_INPUT)
        end
      end

      div(class: "flex items-center gap-2") do
        filter_btn(filter_count)
      end
    end

    def filter_btn(filter_count)
      a(href: filter_analytics_provider_performance_path(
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

    def success_bar(rate, badge_class)
      div(class: "flex items-center gap-2 justify-end") do
        div(class: "w-20 bg-gray-100 rounded-full", style: "height:4px") do
          div(class: "rounded-full h-full",
              style: "width:#{[ rate, 100 ].min}%;background:#{rate_color(rate)}")
        end
        span(class: "#{BADGE_XS} #{badge_class} tabular-nums") { plain "#{rate}%" }
      end
    end

    def rate_color(rate)
      return GREEN if rate >= 90
      return AMBER if rate >= 70
      RED
    end

    def format_latency(secs)
      return "—" if secs.nil? || secs <= 0
      return "#{secs}s" if secs < 60
      "#{(secs / 60.0).round(1)}m"
    end

    def bar_height(n)
      [ n * 44 + 24, 200 ].max
    end
  end
end
