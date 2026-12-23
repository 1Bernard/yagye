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
      "mobile_money"  => UI::Theme::BRAND,
      "card"          => "#8b5cf6",
      "bank_transfer" => "#06b6d4"
    }.freeze

    FALLBACK_CHART_COLORS = [UI::Theme::BRAND, "#8b5cf6", "#06b6d4", UI::Theme::AMBER, "#ec4899", "#10b981", "#f97316"].freeze

    CURRENCY_PREFIXES = { "GHS" => "GH₵", "USD" => "$", "EUR" => "€", "GBP" => "£" }.freeze

    def initialize(rows:, total_fees:, from:, to:, currency:, total_tx_count: nil, query: nil, has_custom_range: false, internal_staff: false, momo_breakdown: nil, card_breakdown: nil, orch_rows: [], orch_total_fees: 0, disbursement_total: 0)
      @rows               = rows
      @total_fees         = total_fees
      @total_tx_count     = total_tx_count
      @orch_rows          = orch_rows
      @orch_total_fees    = orch_total_fees
      @disbursement_total = disbursement_total
      @from               = from
      @to                 = to
      @currency           = currency
      @query              = query
      @has_custom_range   = has_custom_range
      @internal_staff     = internal_staff
      @momo_breakdown     = momo_breakdown
      @card_breakdown     = card_breakdown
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
        fees_table
        orchestration_section
        disbursement_fee_section
      end
    end

    private

    CURRENCIES = %w[GHS USD EUR GBP].freeze

    def analytics_tabs
      q_params = {
        from:     (@from.to_date.iso8601 if @has_custom_range),
        to:       (@to.to_date.iso8601   if @has_custom_range),
        currency: (@currency unless @currency == "GHS")
      }.compact

      div(class: "flex items-center justify-between gap-4 mb-1") do
        render UI::Tabs.new do |t|
          t.tab "Fee Statement",       href: analytics_fee_statement_path(q_params),        active: true
          t.tab "Channel Performance", href: analytics_provider_performance_path(q_params), active: false
        end
        currency_switcher(base_path: :analytics_fee_statement_path, q_params: q_params)
      end
    end

    def currency_switcher(base_path:, q_params:)
      div(class: "flex items-center gap-1 bg-gray-100 rounded-lg p-0.5 flex-shrink-0") do
        CURRENCIES.each do |cur|
          active = cur == @currency
          href   = send(base_path, q_params.merge(currency: cur == "GHS" ? nil : cur).compact)
          a(href: href,
            class: "px-3 py-1 rounded-md text-[12px] font-medium transition-all " \
                   "#{ active ? 'bg-white text-gray-900 shadow-sm' : 'text-gray-500 hover:text-gray-700' }") do
            plain cur
          end
        end
      end
    end

    def summary_band
      tx_count    = @total_tx_count || @rows.sum(&:tx_count)
      gross_total = @rows.sum(&:gross_volume)
      avg_pct     = gross_total > 0 ? (@total_fees.to_f / gross_total * 100).round(2) : 0.0

      fees_label  = @internal_staff ? "Total Fees"  : "Fees Paid"
      fees_sub    = @internal_staff ? "Platform fees collected across all rails" : "Platform fees charged across your payment methods"
      group_label = @internal_staff ? "Providers"   : "Payment Methods"
      tx_sub      = @total_tx_count ? "Across all currencies in this period" : fees_sub

      render UI::Grid.new(columns: 3) do
        stat_cell(
          fees_label,
          format_money(@total_fees, currency: @currency),
          sub: gross_total > 0 ? "#{avg_pct}% avg effective rate across all rails" : "No settled volume in this period"
        )
        stat_cell(
          "Transactions",
          number_with_delimiter(tx_count),
          sub: tx_sub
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

      bar_title  = @internal_staff ? "Fees by channel"          : "Fees by payment method"
      bar_sub    = @internal_staff ? "Total platform fees collected per rail" : "Platform fees across your payment rails"
      donut_sub  = @internal_staff ? "Share of total platform fees by provider" : "Share of fees by payment method"

      div(class: "grid grid-cols-1 lg:grid-cols-12 gap-4 mb-5") do
        div(class: "lg:col-span-7") do
          chart_card(bar_title, bar_sub) do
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
          chart_card("Fee distribution", donut_sub) do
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

    # Dispatches to the ops datatable (providers as flat rows) or the merchant
    # integrated table (payment methods as parent rows with PSP/network sub-rows).
    def fees_table
      @internal_staff ? fees_table_ops : fees_table_merchant
    end

    # Shown below the main table when Model B payments (merchant-owned PSP credentials)
    # are present in the period. The PSP settled directly to the merchant — Yagye
    # collected an orchestration routing fee only and never held these funds.
    def orchestration_section
      return if @orch_rows.empty?

      div(class: "mt-6") do
        div(class: "flex items-center gap-2.5 mb-1") do
          p(class: TYPE_TITLE) { plain "Orchestration fees" }
          span(class: "#{BADGE_XS} #{STATUS_INFO}") { plain "Model B" }
        end
        p(class: "#{TYPE_CAPTION} mb-4 max-w-2xl") do
          plain "These payments were routed through merchant-owned PSP credentials. " \
                "The PSP settled directly to the merchant's bank account — Yagye collected " \
                "an orchestration routing fee only and has no settlement responsibility for these funds."
        end

        render UI::Grid.new(columns: 3) do
          stat_cell(
            @internal_staff ? "Orchestration fees collected" : "Orchestration fees paid",
            format_money(@orch_total_fees, currency: @currency),
            sub: "#{@orch_rows.sum(&:tx_count)} transactions routed via merchant PSP"
          )
          stat_cell(
            "Gross volume (PSP-settled)",
            format_money(@orch_rows.sum(&:gross_volume), currency: @currency),
            sub: "Settled directly by merchant's PSP — not held by Yagye"
          )
          stat_cell(
            "Providers",
            @orch_rows.size.to_s,
            sub: "Merchant-owned PSP credentials"
          )
        end

        div(class: "mt-4") do
          render UI::Datatable.new(
            records:       @orch_rows,
            empty_title:   "No orchestration fee data",
            empty_message: "",
            empty_icon:    :tag
          ) do |t|
            row_label_fn = method(:row_label)
            row_color_fn = method(:row_color)

            t.column("Provider") do |r, i|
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

            t.column("Gross volume (PSP-settled)", class: "text-right tabular-nums") do |r|
              plain format_money(r.gross_volume, currency: r.currency)
            end

            t.column("Orchestration fee", class: "text-right font-semibold text-gray-900 tabular-nums") do |r|
              plain format_money(r.total_fees, currency: r.currency)
            end

            t.column("Fee %", class: "text-right tabular-nums") do |r|
              pct = r.gross_volume > 0 ? (r.total_fees.to_f / r.gross_volume * 100).round(2) : 0.0
              span(class: "#{BADGE_XS} #{STATUS_NEUTRAL}") { plain "#{pct}%" }
            end
          end
        end
      end
    end

    def disbursement_fee_section
      return if @disbursement_total.zero?

      div(class: "mt-6") do
        div(class: "flex items-center gap-2.5 mb-1") do
          p(class: TYPE_TITLE) { plain "Disbursement fees" }
        end
        p(class: "#{TYPE_CAPTION} mb-4 max-w-2xl") do
          plain "Fees charged on merchant-initiated disbursements to sub-party recipients. " \
                "Deducted from the merchant's settlement balance at the time of payout."
        end

        render UI::Grid.new(columns: 3) do
          stat_cell(
            @internal_staff ? "Disbursement fees collected" : "Disbursement fees paid",
            format_money(@disbursement_total, currency: @currency),
            sub: "Total fees on paid disbursements in this period"
          )
        end
      end
    end

    def fees_table_ops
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

        row_label_fn  = method(:row_label)
        row_color_fn  = method(:row_color)

        t.column("Provider") do |r, i|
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

        t.column("Yagye fees", class: "text-right font-semibold text-gray-900 tabular-nums") do |r|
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

    # PSP-style integrated table: each payment method is a parent row; its
    # underlying PSP/network providers appear as indented sub-rows directly beneath.
    def fees_table_merchant
      total_fees      = @rows.sum(&:total_fees).to_f
      provider_colors = Payments::VolumeSummaryQuery::PROVIDER_COLORS

      div(class: "#{SURFACE_CARD} overflow-hidden") do
        div(class: "px-5 py-3 border-b border-gray-100 flex items-center justify-between gap-3") do
          toolbar_content
        end

        if @rows.empty?
          div(class: "py-16 flex flex-col items-center gap-2") do
            span(class: "w-7 h-7 text-gray-300") { render UI::Icon.new(:tag, class: "w-full h-full") }
            p(class: "text-[13px] font-medium text-gray-500 mt-1") { plain "No fee data for this period" }
            p(class: "#{TYPE_CAPTION} text-center") { plain "No paid transactions with fees found for the selected date range." }
          end
        else
          div(class: "overflow-x-auto") do
            table(class: "w-full text-sm") do
              thead do
                tr(class: "border-b border-gray-100 bg-gray-50/40") do
                  th(class: "#{TABLE_CELL} text-right text-gray-400 font-medium w-8") { plain "#" }
                  th(class: "#{TABLE_CELL} text-left text-gray-500 font-medium") { plain "Payment Method" }
                  th(class: "#{TABLE_CELL} text-right text-gray-500 font-medium") { plain "Transactions" }
                  th(class: "#{TABLE_CELL} text-right text-gray-500 font-medium") { plain "Gross volume" }
                  th(class: "#{TABLE_CELL} text-right text-gray-500 font-medium") { plain "Net payout" }
                  th(class: "#{TABLE_CELL} text-right text-gray-500 font-medium") { plain "Fees paid" }
                  th(class: "#{TABLE_CELL} text-right text-gray-500 font-medium") { plain "Fee %" }
                  th(class: "#{TABLE_CELL} text-right text-gray-500 font-medium") { plain "Share" }
                end
              end
              tbody do
                @rows.each_with_index do |r, i|
                  label    = row_label(r)
                  color    = row_color(r, i)
                  fee_pct  = r.gross_volume > 0 ? (r.total_fees.to_f / r.gross_volume * 100).round(2) : 0.0
                  share    = total_fees > 0 ? (r.total_fees.to_f / total_fees * 100).round(1) : 0.0
                  children = breakdown_for(r)

                  tr(class: "border-b border-gray-100 hover:bg-gray-50/50 transition-colors") do
                    td(class: "#{TABLE_CELL} text-right text-gray-400 tabular-nums") { plain (i + 1).to_s }
                    td(class: TABLE_CELL) do
                      div(class: "flex items-center gap-2.5") do
                        span(class: "w-2.5 h-2.5 rounded-full flex-shrink-0", style: "background:#{color}")
                        span(class: "text-[13px] font-semibold text-gray-900") { plain label }
                        if children.present?
                          ct           = children.size
                          network_term = r.provider.to_s == "mobile_money" ? "network" : "PSP"
                          span(class: "ml-0.5 text-[10px] text-gray-400 font-normal") do
                            plain "#{ct} #{ct == 1 ? network_term : "#{network_term}s"}"
                          end
                        end
                      end
                    end
                    td(class: "#{TABLE_CELL} text-right tabular-nums text-gray-700") { plain number_with_delimiter(r.tx_count) }
                    td(class: "#{TABLE_CELL} text-right tabular-nums text-gray-700") { plain format_money(r.gross_volume, currency: r.currency) }
                    td(class: "#{TABLE_CELL} text-right tabular-nums text-gray-700") { plain format_money(r.net_volume, currency: r.currency) }
                    td(class: "#{TABLE_CELL} text-right font-semibold text-gray-900 tabular-nums") { plain format_money(r.total_fees, currency: r.currency) }
                    td(class: "#{TABLE_CELL} text-right tabular-nums") do
                      span(class: "#{BADGE_XS} #{fee_pct > 2.0 ? STATUS_WARNING : STATUS_NEUTRAL}") { plain "#{fee_pct}%" }
                    end
                    td(class: "#{TABLE_CELL} text-right") { share_bar(share, color) }
                  end

                  next if children.blank?
                  parent_fees = r.total_fees.to_f

                  children.each_with_index do |child, ci|
                    child_label = PROVIDER_LABELS.fetch(child.provider.to_s, child.provider.to_s.humanize)
                    child_color = provider_colors.fetch(child.provider.to_s, FALLBACK_CHART_COLORS[ci % FALLBACK_CHART_COLORS.size])
                    child_pct   = child.gross_volume > 0 ? (child.total_fees.to_f / child.gross_volume * 100).round(2) : 0.0
                    child_share = parent_fees > 0 ? (child.total_fees.to_f / parent_fees * 100).round(1) : 0.0

                    tr(class: "border-b border-gray-50 bg-gray-50/40 hover:bg-gray-50 transition-colors") do
                      td(class: TABLE_CELL)
                      td(class: TABLE_CELL) do
                        div(class: "flex items-center gap-2 pl-6") do
                          span(class: "w-1.5 h-1.5 rounded-full flex-shrink-0", style: "background:#{child_color}")
                          span(class: "text-[12px] text-gray-600") { plain child_label }
                        end
                      end
                      td(class: "#{TABLE_CELL} text-right tabular-nums text-[12px] text-gray-500") { plain number_with_delimiter(child.tx_count) }
                      td(class: "#{TABLE_CELL} text-right tabular-nums text-[12px] text-gray-500") { plain format_money(child.gross_volume, currency: child.currency) }
                      td(class: "#{TABLE_CELL} text-right tabular-nums text-[12px] text-gray-500") { plain format_money(child.net_volume, currency: child.currency) }
                      td(class: "#{TABLE_CELL} text-right tabular-nums text-[12px] font-medium text-gray-700") { plain format_money(child.total_fees, currency: child.currency) }
                      td(class: "#{TABLE_CELL} text-right tabular-nums") do
                        span(class: "#{BADGE_XS} #{child_pct > 2.0 ? STATUS_WARNING : STATUS_NEUTRAL}") { plain "#{child_pct}%" }
                      end
                      td(class: "#{TABLE_CELL} text-right") { share_bar(child_share, child_color) }
                    end
                  end
                end
              end

              if @rows.size > 1
                tfoot { merchant_total_row(total_fees) }
              end
            end
          end
        end
      end
    end

    def breakdown_for(row)
      case row.provider.to_s
      when "mobile_money" then @momo_breakdown
      when "card"         then @card_breakdown
      end
    end

    def share_bar(pct, color)
      div(class: "flex items-center gap-2 justify-end") do
        div(class: "w-16 bg-gray-100 rounded-full", style: "height:3px") do
          div(class: "rounded-full h-full", style: "width:#{[ pct, 100 ].min}%;background:#{color}")
        end
        span(class: "text-[11px] text-gray-500 tabular-nums w-9 text-right") { plain "#{pct}%" }
      end
    end

    def merchant_total_row(total_fees)
      total_gross = @rows.sum(&:gross_volume)
      total_net   = @rows.sum(&:net_volume)
      total_tx    = @rows.sum(&:tx_count)
      total_pct   = total_gross > 0 ? (total_fees / total_gross * 100).round(2) : 0.0
      currency    = @rows.first&.currency || @currency

      tr(class: "bg-gray-50/70 border-t border-gray-200") do
        td(class: TABLE_CELL)
        td(class: "#{TABLE_CELL} font-semibold text-gray-900") { plain "Total" }
        td(class: "#{TABLE_CELL} text-right font-semibold text-gray-900 tabular-nums") { plain number_with_delimiter(total_tx) }
        td(class: "#{TABLE_CELL} text-right font-semibold text-gray-900 tabular-nums") { plain format_money(total_gross, currency: currency) }
        td(class: "#{TABLE_CELL} text-right font-semibold text-gray-900 tabular-nums") { plain format_money(total_net, currency: currency) }
        td(class: "#{TABLE_CELL} text-right font-bold text-gray-900 tabular-nums") { plain format_money(total_fees.to_i, currency: currency) }
        td(class: "#{TABLE_CELL} text-right tabular-nums") do
          span(class: "#{BADGE_XS} #{STATUS_NEUTRAL}") { plain "#{total_pct}% avg" }
        end
        td(class: TABLE_CELL)
      end
    end

    def toolbar_content
      filter_count = [
        (@currency.present? && @currency != "GHS" ? true : nil),
        (@has_custom_range ? true : nil)
      ].compact.count

      placeholder = @internal_staff ? "Search provider…" : "Search payment method…"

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
                placeholder: placeholder,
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
