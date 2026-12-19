# frozen_string_literal: true

module Dashboard
  class IndexView < ApplicationComponent
    include UI::Theme

    PERIOD_LABELS = {
      "mtd" => "This month",
      "7d"  => "Last 7 days",
      "30d" => "Last 30 days",
      "90d" => "Last 90 days"
    }.freeze

    def initialize(volume:, tx_count:, success_rate:, pending_count:, failed_count:,
                   prev_volume: 0, prev_tx_count: 0, success_count: 0,
                   net_volume: nil, refunded_volume: 0, refunded_count: 0,
                   disputes_count: 0, kyb_pending_count: nil,
                   active_merchant_count: nil,
                   chart_dates: [], chart_values: [],
                   provider_data: [], momo_provider_data: [], method_data: [],
                   recent_payments: [],
                   fx_currency: "GHS", fx_rate: nil, fx_corridor: [],
                   is_ops: false, network_health: [],
                   upcoming_payout: nil, payout_balance: nil, wallet_balance: nil,
                   feed_stream_key: nil, dashboard_api_keys: [],
                   advisory_mode: nil, advisory: nil,
                   ai_insight: nil,
                   show_kyb_modal: false, period: "mtd",
                   period_from: Date.current.beginning_of_month, period_to: Date.current)
      @volume                = volume
      @net_volume            = net_volume.nil? ? volume : net_volume
      @refunded_volume       = refunded_volume.to_i
      @refunded_count        = refunded_count.to_i
      @prev_volume           = prev_volume.to_i
      @tx_count              = tx_count
      @prev_tx_count         = prev_tx_count.to_i
      @success_count         = success_count.to_i
      @success_rate          = success_rate
      @pending_count         = pending_count
      @failed_count          = failed_count
      @disputes_count        = disputes_count
      @kyb_pending_count     = kyb_pending_count
      @active_merchant_count = active_merchant_count
      @chart_dates           = chart_dates
      @chart_values          = chart_values
      @provider_data         = provider_data
      @momo_provider_data    = momo_provider_data
      @method_data           = method_data
      @recent_payments       = recent_payments
      @fx_currency           = fx_currency || "GHS"
      @fx_rate               = fx_rate
      @fx_corridor           = fx_corridor
      @is_ops                = is_ops
      @network_health        = network_health
      @upcoming_payout       = upcoming_payout
      @payout_balance        = payout_balance
      @wallet_balance        = wallet_balance
      @feed_stream_key       = feed_stream_key
      @dashboard_api_keys    = dashboard_api_keys
      @advisory_mode         = advisory_mode
      @advisory              = advisory
      @ai_insight            = ai_insight
      @show_kyb_modal        = show_kyb_modal
      @period                = period
      @period_from           = period_from
      @period_to             = period_to
    end

    def view_template
      render Layout::Shell.new(
        active_nav:  :dashboard,
        title:       "Dashboard",
        breadcrumbs: [ { label: "Dashboard" } ],
        modal_src:   @show_kyb_modal ? dashboard_kyb_modal_path : nil
      ) do
        div(data: { controller: "dashboard-refresh",
                    dashboard_refresh_interval_value: "60" }) do
          refresh_bar
          kpi_row
          middle_row
          breakdown_row
          ai_insights_row
        end
      end
    end

    private

    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    # REFRESH BAR
    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    def refresh_bar
      div(class: "flex items-center justify-between gap-3 mb-4") do
        # Left: period filter (primary — drives all data)
        div(class: "flex items-center gap-3") do
          period_toggle
          inline_network_chips
        end

        # Right: display preferences + refresh
        div(class: "flex items-center gap-3") do
          fx_corridor_rates
          fx_toggle
          button(type: "button", title: "Refresh",
                 class: "flex items-center justify-center w-7 h-7 rounded-lg " \
                        "border border-gray-200 bg-white hover:border-gray-300 " \
                        "transition-colors cursor-pointer flex-shrink-0",
                 data: { action: "click->dashboard-refresh#reload" }) do
            span(class: "flex w-[13px] h-[13px] text-gray-400") do
              render UI::Icon.new(:refresh, class: "w-full h-full")
            end
          end
        end
      end
    end

    def inline_network_chips
      return if @network_health.blank?
      return if @network_health.all? { |n| n[:status] == :no_data }

      div(class: "hidden sm:flex items-center gap-1.5") do
        span(class: "text-[10.5px] font-bold text-gray-400 uppercase tracking-wide mr-1") { plain "Network" }
        @network_health.each { |n| compact_network_chip(n) }
      end
    end

    def compact_network_chip(n)
      dot_color = network_dot_color(n[:status])
      span(class: "flex items-center gap-1.5 px-2.5 py-1 bg-gray-50 rounded-lg border border-gray-100") do
        span(class: "w-1.5 h-1.5 rounded-full flex-shrink-0", style: "background:#{dot_color}")
        span(class: "text-[11.5px] font-medium text-gray-700") { plain n[:name] }
        if n[:rate]
          span(class: "text-[11px] tabular-nums text-gray-400") { plain "#{n[:rate]}%" }
        end
      end
    end

    def fx_corridor_rates
      return if @fx_corridor.blank?

      syms = { "USD" => "$", "EUR" => "€", "GBP" => "£" }
      rates_text = @fx_corridor.filter_map do |r|
        next if r[:rate].to_f.zero?
        inverse = (1.0 / r[:rate]).round(2)
        sym = syms.fetch(r[:currency], r[:currency])
        "1#{sym} = GHS #{sprintf('%.2f', inverse)}"
      end.join(" · ")

      return if rates_text.blank?

      span(class: "#{TYPE_CAPTION} hidden sm:inline") { plain rates_text }
    end

    def period_toggle
      custom_active = @period == "custom"
      custom_from   = custom_active ? @period_from&.strftime("%Y-%m-%d") : nil
      custom_to     = custom_active ? @period_to&.strftime("%Y-%m-%d")   : nil
      custom_label  = custom_active && custom_from ? custom_range_label : "Custom"

      div(class: "flex items-center gap-1") do
        # Quick preset tabs (MTD / 7D / 30D / 90D)
        div(class: "flex items-center gap-1 bg-gray-100 rounded-lg p-[3px]") do
          PERIOD_LABELS.each do |key, _label|
            active    = key == @period
            state_cls = active ? "bg-white text-gray-900 shadow-sm" : "text-gray-500 hover:text-gray-700"
            a(href: authenticated_root_path(period: key, fx_currency: @fx_currency),
              class: "px-3 py-[5px] rounded-md text-[11.5px] font-semibold transition-colors no-underline #{state_cls}") do
              plain({ "mtd" => "MTD", "7d" => "7D", "30d" => "30D", "90d" => "90D" }.fetch(key, key.upcase))
            end
          end
        end

        # Custom date range — popover trigger styled as a standalone tab
        form(action: authenticated_root_path, method: "get") do
          input(type: "hidden", name: "period",      value: "custom")
          input(type: "hidden", name: "fx_currency", value: @fx_currency)

          render UI::Filter::DateRange.new(
            from:            custom_from,
            to:              custom_to,
            show_presets:    false,
            trigger_variant: :tab,
            trigger_label:   custom_label,
            active:          custom_active
          )
        end
      end
    end

    def custom_range_label
      fmt = ->(d) { d.strftime("%-d %b") }
      return "Custom" unless @period_from

      @period_to ? "#{fmt.call(@period_from)} – #{fmt.call(@period_to)}" : fmt.call(@period_from)
    end

    def fx_toggle
      currencies = %w[GHS USD EUR GBP]
      div(class: "flex items-center gap-1 bg-gray-100 rounded-lg p-[3px]") do
        currencies.each do |cur|
          active    = cur == @fx_currency
          state_cls = active ? "bg-white text-gray-900 shadow-sm" : "text-gray-500 hover:text-gray-700"
          a(href: authenticated_root_path(fx_currency: cur, period: @period),
            class: "px-3 py-[5px] rounded-md text-[11.5px] font-semibold transition-colors no-underline #{state_cls}") do
            plain cur
          end
        end
      end
    end

    def network_dot_color(status)
      case status
      when :healthy   then GREEN
      when :degraded  then AMBER
      when :disrupted then RED
      else                 "#9CA3AF"
      end
    end

    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    # ROW 1: 4-CARD KPI ROW (Calm, typography-led, no hover box-shadow)
    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    def kpi_row
      div(class: "grid grid-cols-2 @lg:grid-cols-4 gap-4 mb-5") do
        # 1. Gross Volume
        kpi_card(
          label: "Gross Volume",
          value: format_volume,
          delta: volume_delta,
          sub:   fx_volume_sub || refund_sub_label || prev_volume_label || period_display_label
        )

        # 2. Transactions
        kpi_card(
          label:  "Transactions",
          value:  number_with_delimiter(@tx_count),
          delta:  tx_delta,
          funnel: @tx_count.to_i.positive? ? { success: @success_count - @refunded_count, refunded: @refunded_count, failed: @failed_count, pending: @pending_count } : nil,
          sub:    "Total payments this month"
        )

        # 3. Success Rate
        kpi_card(
          label: "Success Rate",
          value: rate_label,
          sub:   failed_sub_label || (@success_rate ? "#{number_with_delimiter(@success_count)} of #{number_with_delimiter(@tx_count)} succeeded" : "No transactions yet")
        )

        # 4. Active Merchants (Ops) or Pending (Merchant)
        if @active_merchant_count
          kpi_card(
            label: "Active Merchants",
            value: number_with_delimiter(@active_merchant_count),
            sub:   kyb_sub_label || disputes_sub_label || "Transacting in live mode"
          )
        else
          kpi_card(
            label: "Pending",
            value: number_with_delimiter(@pending_count),
            sub:   disputes_sub_label || (@pending_count.to_i.zero? ? "All payments settled" : "Awaiting provider confirmation")
          )
        end
      end
    end

    def kpi_card(label:, value:, delta: nil, sub: nil, funnel: nil)
      div(class: "bg-white border border-gray-100 rounded-2xl p-5 flex flex-col justify-between min-h-[132px]") do
        # Top Row: Clean Label + Delta Pill (only when a real delta exists)
        div(class: "flex items-center justify-between gap-2") do
          span(class: "text-[13px] font-medium text-gray-500 truncate") { plain label }

          if delta
            pos = delta.to_f >= 0
            span(class: "inline-flex items-center text-[11px] font-semibold px-2 py-[2px] rounded-md tabular-nums flex-shrink-0",
                 style: "color:#{pos ? GREEN : RED};background:#{pos ? TINT_GREEN : TINT_RED}") do
              plain "#{pos ? '+' : '-'}#{delta.abs}%"
            end
          end
        end

        # Middle Row: Refined Split-Currency Hero Figure
        div(class: "my-2") do
          render_formatted_metric_value(value)
        end

        # Bottom Row: Subtle Caption or Compact Funnel Bar
        div do
          if funnel
            mini_funnel_bar(funnel)
          elsif sub
            p(class: "#{TYPE_CAPTION} truncate") do
              if delta
                pos = delta.to_f >= 0
                plain "#{pos ? 'Up' : 'Down'} #{delta.abs}% vs prev. period"
              else
                plain sub
              end
            end
          end
        end
      end
    end

    # Splits "GHS 21,029.75" into muted "GHS" prefix + bold "21,029" + softer ".75"
    def render_formatted_metric_value(value)
      str = value.to_s
      if (m = str.match(/\A([A-Z]{3})\s+([\d,]+)(\.\d{2})\z/))
        div(class: "flex items-baseline gap-1.5 min-w-0") do
          span(class: "text-[13px] font-semibold text-gray-400 tracking-tight") { plain m[1] }
          span(class: "font-display text-[26px] font-extrabold tracking-[-0.03em] tabular-nums leading-none text-gray-900") do
            plain m[2]
            span(class: "text-[17px] font-bold text-gray-400") { plain m[3] }
          end
        end
      else
        p(class: "font-display text-[26px] font-extrabold tracking-[-0.03em] tabular-nums leading-none text-gray-900") do
          plain str
        end
      end
    end

    def mini_funnel_bar(funnel)
      paid_pct     = pct_of(@tx_count, funnel[:success])
      refunded_pct = pct_of(@tx_count, funnel[:refunded])
      failed_pct   = pct_of(@tx_count, funnel[:failed])
      pending_pct  = pct_of(@tx_count, funnel[:pending])

      div do
        div(class: "flex gap-px rounded-full overflow-hidden mb-1.5", style: "height:4px;") do
          div(style: "flex:#{paid_pct};background:#{GREEN}")      if paid_pct     > 0
          div(style: "flex:#{refunded_pct};background:#{PURPLE}") if refunded_pct > 0
          div(style: "flex:#{failed_pct};background:#{RED}")      if failed_pct   > 0
          div(style: "flex:#{pending_pct};background:#{AMBER}")   if pending_pct  > 0
        end
        div(class: "flex items-center gap-2.5 flex-wrap") do
          mini_funnel_dot(funnel[:success],  "paid",     GREEN)
          mini_funnel_dot(funnel[:refunded], "refunded", PURPLE)
          mini_funnel_dot(funnel[:failed],   "failed",   RED)
          mini_funnel_dot(funnel[:pending],  "pending",  AMBER)
        end
      end
    end

    def mini_funnel_dot(count, label, color)
      return if count.to_i.zero?
      div(class: "flex items-center gap-1") do
        span(class: "w-[5px] h-[5px] rounded-full flex-shrink-0", style: "background:#{color}")
        span(class: "text-[11px] font-medium text-gray-500") do
          plain "#{number_with_delimiter(count)} #{label}"
        end
      end
    end

    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    # ROW 2: TRANSACTION VOLUME CHART (LEFT 8) + PAYOUT & ACTIONS CARD (RIGHT 4)
    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    def middle_row
      div(class: "grid grid-cols-1 @lg:grid-cols-12 gap-4 mb-5 items-stretch") do
        div(class: "@lg:col-span-8 flex flex-col") { chart_card }
        div(class: "@lg:col-span-4 flex flex-col gap-4") do
          if show_business_digest_widget?
            render Dashboard::BusinessDigestComponent.new(advisory: @advisory, mode: @advisory_mode)
            payout_and_actions_card
          else
            payout_and_actions_card
            api_keys_dashboard_widget if show_dashboard_api_keys_widget?
          end
        end
      end
    end

    def chart_card
      div(class: "bg-white border border-gray-100 rounded-2xl flex-1 flex flex-col justify-between") do
        div(class: "flex items-center justify-between px-6 pt-5 pb-0") do
          div do
            p(class: TYPE_TITLE) { plain "Transaction Volume" }
            p(class: "#{TYPE_CAPTION} mt-1") { plain "Daily volume (gross) · #{@fx_currency} · #{period_display_label}" }
          end
        end

        div(class: "px-6 pt-4 pb-5") do
          render UI::Chart::Line.new(labels: @chart_dates, data: @chart_values, dataset_label: "Volume", area: true, height: 270)
        end
      end
    end

    # ── Right Card: Calm, Typography-Led Payout Balance & Quick Actions ──────

    def payout_and_actions_card
      if @is_ops
        ops_payout_and_actions_card
      else
        merchant_payout_and_actions_card
      end
    end

    def merchant_payout_and_actions_card
      pb = @payout_balance
      wb = @wallet_balance
      balance_str = if pb
        format_money(pb[:balance], currency: pb[:currency])
      elsif wb
        format_money(wb[:available], currency: wb[:currency])
      else
        format_money(0)
      end

      div(class: "bg-white border border-gray-100 rounded-2xl p-5 flex-1 flex flex-col justify-between") do
        div do
          # 1. Payout Balance Header & Amount
          div(class: "flex items-center justify-between gap-2") do
            span(class: "text-[13px] font-medium text-gray-500") { plain "Payout Balance" }
            if pb
              span(class: TYPE_CAPTION) do
                plain "#{number_with_delimiter(pb[:payment_count])} payment#{pb[:payment_count] == 1 ? '' : 's'}"
                plain " since #{pb[:cycle_start].strftime('%-d %b')}" if pb[:cycle_start]
              end
            end
          end

          div(class: "mt-2.5 mb-4") do
            render_formatted_metric_value(balance_str)
          end

          # 2. Next Payout Row
          div(class: "py-3.5 border-t border-gray-100 flex items-center justify-between gap-3") do
            span(class: "text-[12.5px] text-gray-500") { plain "Next payout" }
            if pb && pb[:next_payout_date]
              div(class: "flex items-center gap-2") do
                span(class: "text-[13px] font-semibold text-gray-900") do
                  plain pb[:next_payout_date].strftime("%a, %-d %b")
                end
                if pb[:next_payout_amount]
                  span(class: "text-[12px] font-mono text-gray-600") do
                    plain format_money(pb[:next_payout_amount], currency: pb[:currency])
                  end
                end
                payout_state_chip(pb[:next_payout_state]) if pb[:next_payout_state]
              end
            else
              span(class: "text-[12.5px] font-medium text-gray-400") { plain "None scheduled" }
            end
          end

          # 3. Optional Wallet Breakdown (only when portal_merchant_balances has non-zero rows)
          if wb
            div(class: "py-3 border-t border-gray-100 grid grid-cols-3 gap-3") do
              wallet_mini_cell("Available",  wb[:available],  wb[:currency], highlight: true)
              wallet_mini_cell("Pending",    wb[:pending],    wb[:currency])
              wallet_mini_cell("In transit", wb[:in_transit], wb[:currency])
            end
          end
        end

        # 4. Monochrome Quick Actions List
        div(class: "pt-3.5 border-t border-gray-100") do
          div(class: "flex flex-col gap-1") do
            action_buttons
          end
        end
      end
    end

    def wallet_mini_cell(label, amount, currency, highlight: false)
      div do
        p(class: "#{TYPE_CAPTION} truncate") { plain label }
        p(class: "#{highlight ? 'text-gray-900 font-bold' : 'text-gray-700 font-semibold'} text-[12px] tabular-nums mt-0.5 truncate") do
          plain format_money(amount.to_i, currency: currency)
        end
      end
    end

    def ops_payout_and_actions_card
      pu = @upcoming_payout
      total_str = pu && pu[:kind] == :ops ? format_money(pu[:total], currency: pu[:currency]) : format_money(0)

      div(class: "bg-white border border-gray-100 rounded-2xl p-5 flex-1 flex flex-col justify-between") do
        div do
          # 1. Upcoming Payouts Header & Total
          div(class: "flex items-center justify-between gap-2") do
            span(class: "text-[13px] font-medium text-gray-500") { plain "Upcoming Payouts" }
            if pu && pu[:kind] == :ops && pu[:count].to_i > 0
              span(class: TYPE_CAPTION) { plain "#{number_with_delimiter(pu[:count])} scheduled" }
            end
          end

          div(class: "mt-2.5 mb-4") do
            render_formatted_metric_value(total_str)
          end

          # 2. Next Settlement Batch Row
          div(class: "py-3.5 border-t border-gray-100 flex items-center justify-between gap-3") do
            span(class: "text-[12.5px] text-gray-500") { plain "Next settlement batch" }
            if pu && pu[:kind] == :ops && pu[:next_date]
              span(class: "text-[13px] font-semibold text-gray-900") do
                plain pu[:next_date].strftime("%a, %-d %b")
              end
            else
              span(class: "text-[12.5px] font-medium text-gray-400") { plain "None scheduled" }
            end
          end
        end

        # 3. Monochrome Quick Actions List
        div(class: "pt-3.5 border-t border-gray-100") do
          div(class: "flex flex-col gap-1") do
            action_buttons
          end
        end
      end
    end

    def action_buttons
      if @is_ops
        quick_action_row(icon: :shield, label: "Review KYB",         href: kyb_reviews_path)
        quick_action_row(icon: :flag,   label: "Disputes",            href: disputes_path)
        quick_action_row(icon: :layers, label: "Settlements",         href: settlements_path)
      else
        quick_action_row(icon: :link,   label: "New payment link",    href: new_payment_link_path)
        quick_action_row(icon: :users,  label: "Invite team member",  href: new_team_user_path, data: { turbo_frame: "drawer-frame" })
        quick_action_row(icon: :wallet, label: "Request payout",      href: new_payout_request_path, data: { turbo_frame: "drawer-frame" })
      end
    end

    def quick_action_row(icon:, label:, href:, data: {})
      a(href: href, data: data,
        class: "flex items-center justify-between px-3 py-2.5 rounded-xl " \
               "border border-gray-100 hover:border-gray-200 hover:bg-gray-50/70 " \
               "text-[13px] font-medium text-gray-700 hover:text-gray-900 transition-colors no-underline group") do
        div(class: "flex items-center gap-2.5 min-w-0") do
          span(class: "flex w-[14px] h-[14px] text-gray-400 group-hover:text-gray-600 transition-colors flex-shrink-0") do
            render UI::Icon.new(icon, class: "w-full h-full")
          end
          span(class: "truncate") { plain label }
        end
        span(class: "flex w-3.5 h-3.5 text-gray-300 group-hover:text-gray-500 transition-colors flex-shrink-0") do
          render UI::Icon.new(:chev_right, class: "w-full h-full")
        end
      end
    end

    def payout_state_chip(state)
      color, bg = case state
      when "scheduled"               then [ BRAND, TINT_BRAND ]
      when "submitted"               then [ GREEN, TINT_GREEN ]
      when "validating", "reserving" then [ AMBER, TINT_AMBER ]
      else                                [ "#6B7280", "#F3F4F6" ]
      end
      span(class: "text-[10px] font-bold px-[6px] py-[2px] rounded-full capitalize flex-shrink-0",
           style: "color:#{color};background:#{bg}") { plain state.capitalize }
    end

    def pct_of(total, part)
      return 0 if total.to_i.zero?
      (part.to_f / total * 100).round(1)
    end

    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    # API KEYS DASHBOARD WIDGET
    # Shown in the right column (below the payout card) only for merchants in
    # test/simulation mode. When a merchant has no payment volume yet, the KPIs
    # are all zero — this widget gives them immediate access to their integration
    # keys without navigating to Developers → API Keys. Once they go live and
    # have real volume, this widget is hidden (live mode shows the payout card
    # full-height instead).
    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    def show_business_digest_widget?
      !@is_ops && @advisory_mode == "live"
    end

    def show_dashboard_api_keys_widget?
      !@is_ops && Current.mode != "live" && @dashboard_api_keys.any?
    end

    def api_keys_dashboard_widget
      pub = @dashboard_api_keys.find { |k| k.kind == "publishable" }
      sec = @dashboard_api_keys.find { |k| k.kind != "publishable" }

      div(class: "bg-white border border-gray-100 rounded-2xl p-5") do
        # Header
        div(class: "flex items-center justify-between gap-2 mb-4") do
          div(class: "flex items-center gap-2") do
            span(class: "flex w-[14px] h-[14px] text-gray-400 flex-shrink-0") do
              render UI::Icon.new(:key, class: "w-full h-full")
            end
            p(class: "text-[13px] font-medium text-gray-500") { plain "API keys" }
          end
          a(href: developers_path(tab: "api_keys"),
            class: "text-[11.5px] font-medium no-underline flex items-center gap-1 flex-shrink-0 hover:opacity-75 transition-opacity",
            style: "color:#{BRAND}") do
            plain "Manage"
            span(class: "flex w-3 h-3") { render UI::Icon.new(:chev_right, class: "w-full h-full") }
          end
        end

        # Publishable key row — full key is always readable (ypk_ keys are 24 chars total)
        if pub
          dashboard_key_row(
            label:     "Publishable",
            prefix:    pub.key_prefix,
            hint:      "Safe for browser & mobile",
            color_cls: "text-indigo-400",
            full_key:  true
          )
        end

        # Secret key row
        if sec
          div(class: "mt-3 #{pub ? 'pt-3 border-t border-gray-100' : ''}") do
            dashboard_key_row(
              label:    "Secret",
              prefix:   sec.key_prefix,
              hint:     "Server-side only",
              color_cls: "text-amber-400"
            )
          end
        end
      end
    end

    def dashboard_key_row(label:, prefix:, hint:, color_cls:, full_key: false)
      p(class: "text-[10.5px] font-semibold text-gray-400 uppercase tracking-wide mb-1.5") { plain label }
      div(class: "flex items-center gap-2 bg-gray-50 rounded-lg px-3 py-2") do
        code(class: "flex-1 min-w-0 text-[11.5px] font-mono text-gray-700 truncate") do
          plain(full_key ? prefix : "#{prefix}...")
        end
        button(type: "button",
               class: "flex items-center gap-[3px] px-[5px] h-[22px] rounded-md text-gray-400 " \
                      "hover:text-gray-700 hover:bg-white transition-colors border-0 bg-transparent cursor-pointer flex-shrink-0",
               data: { controller: "clipboard", clipboard_text_value: prefix,
                       action: "click->clipboard#copy" }) do
          span(class: "flex w-[11px] h-[11px] flex-shrink-0") { render UI::Icon.new(:copy, class: "w-full h-full") }
          span(class: "text-[10px] font-medium text-green-600", data: { clipboard_target: "label" }) { }
        end
      end
      p(class: "#{TYPE_CAPTION} mt-1 px-0.5") { plain hint }
    end

    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    # ROW 4: AI INSIGHTS ROW
    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    def ai_insights_row
      return if @is_ops
      insight = @ai_insight
      return unless insight&.insights.present?

      div(class: "mt-5") do
        div(class: "bg-white border border-gray-100 rounded-2xl p-5") do
          div(class: "flex items-center justify-between mb-4") do
            div do
              p(class: TYPE_TITLE) { plain "Merchant Intelligence" }
              p(class: "#{TYPE_CAPTION} mt-[3px]") do
                generated = insight.generated_at
                plain generated ? "Updated #{time_ago_in_words(generated)} ago" : "AI-generated insights"
              end
            end
            span(class: "inline-flex items-center gap-1.5 text-[11px] font-semibold px-2.5 py-1 rounded-full",
                 style: "color:#{BRAND_DARK};background:#{TINT_BRAND}") do
              plain "✦ AI"
            end
          end

          div(class: "grid grid-cols-1 @md:grid-cols-2 gap-3") do
            insight.insights.each do |i|
              ai_insight_tile(i)
            end
          end
        end
      end
    end

    INSIGHT_CATEGORY_CFG = {
      "Churn risk" => { color: "#DC2626", bg: "rgba(220,38,38,0.07)" },
      "Revenue"    => { color: "#059669", bg: "rgba(5,150,105,0.07)" },
      "Operations" => { color: "#7C3AED", bg: "rgba(124,58,237,0.07)" },
      "Growth"     => { color: "#D97706", bg: "rgba(217,119,6,0.07)"  }
    }.freeze

    def ai_insight_tile(insight)
      cfg = INSIGHT_CATEGORY_CFG[insight["category"]] || { color: BRAND_DARK, bg: TINT_BRAND }

      div(class: "rounded-xl p-4", style: "background:#{cfg[:bg]};border:1px solid #{cfg[:color]}1a") do
        div(class: "flex items-center gap-2 mb-2") do
          span(class: "text-[10px] font-bold uppercase tracking-wider px-2 py-[2px] rounded-full",
               style: "color:#{cfg[:color]};background:#{cfg[:bg]}") do
            plain insight["category"]
          end
        end
        p(class: "text-[13px] font-semibold text-gray-900 mb-1") { plain insight["headline"] }
        p(class: "text-[12px] text-gray-600 leading-relaxed")     { plain insight["body"] }
      end
    end

    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    # ROW 3: BREAKDOWN ROW — 3 equal cards (Calm, clean typography)
    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    def breakdown_row
      div(class: "grid grid-cols-1 @md:grid-cols-3 gap-4 items-stretch") do
        provider_split_card
        method_split_card
        @is_ops ? review_card : activity_card
      end
    end

    # ── Provider split ────────────────────────────────────────────────────────

    # Only the internal test simulator is excluded from the merchant MoMo card.
    # External PSPs (Paystack, Stripe, Flutterwave) can also route MoMo — when
    # they do, we can't see the underlying MNO (the PSP owns that relationship),
    # so we show them at the PSP level alongside native MNO rows.
    MOMO_EXCLUDED_PROVIDERS = [ "simulator" ].to_set.freeze

    def provider_split_card
      if @is_ops
        ops_provider_split_card
      else
        merchant_momo_networks_card
      end
    end

    def ops_provider_split_card
      div(class: "bg-white border border-gray-100 rounded-2xl p-5 flex flex-col justify-between") do
        div do
          card_header("Provider Split", "Volume share by rail (MTD)")

          if @provider_data.empty?
            empty_state("No transaction data yet")
          else
            total = @provider_data.sum { |p| p[:amount] }
            render UI::Chart::Pie.new(
              labels:          @provider_data.map { |p| p[:name] },
              data:            @provider_data.map { |p| p[:amount] / 100.0 },
              colors:          @provider_data.map { |p| p[:color] },
              center_label:    format_money(total, currency: @fx_currency),
              center_sublabel: "total volume",
              height:          170
            )
            div(class: "mt-4 flex flex-col divide-y divide-gray-50") do
              @provider_data.each { |p| legend_row(p) }
            end
            p(class: "text-[10.5px] text-gray-400 mt-3 text-right") { plain "Click a rail to see merchant breakdown" }
          end
        end
      end
    end

    def merchant_momo_networks_card
      raw_momo   = @momo_provider_data.reject { |p| MOMO_EXCLUDED_PROVIDERS.include?(p[:key].to_s) }
      momo_total = raw_momo.sum { |p| p[:amount] }.to_f
      momo_data  = raw_momo.map do |p|
        p.merge(pct: momo_total > 0 ? (p[:amount].to_f / momo_total * 100).round(1) : 0.0)
      end

      div(class: "bg-white border border-gray-100 rounded-2xl p-5 flex flex-col justify-between") do
        div do
          card_header("Mobile Money", "Volume by provider/network (#{period_display_label})")

          if momo_data.empty?
            empty_state("No Mobile Money payments in this period")
          else
            render UI::Chart::Pie.new(
              labels:          momo_data.map { |p| p[:name] },
              data:            momo_data.map { |p| p[:amount] / 100.0 },
              colors:          momo_data.map { |p| p[:color] },
              center_label:    format_money(momo_total.to_i, currency: @fx_currency),
              center_sublabel: "MoMo volume",
              height:          170
            )
            div(class: "mt-4 flex flex-col divide-y divide-gray-50") do
              momo_data.each { |p| div(class: "flex items-center justify-between py-2") { legend_row_inner(p) } }
            end
          end
        end
      end
    end

    # ── Method split ──────────────────────────────────────────────────────────

    def method_split_card
      total_method_vol = @method_data.sum { |m| m[:amount].to_i }

      div(class: "bg-white border border-gray-100 rounded-2xl p-5 flex flex-col justify-between") do
        div do
          card_header("Payment Methods", "Breakdown by method (MTD)")

          if total_method_vol.zero?
            empty_state("No transaction data yet")
          else
            div(class: "mt-2 flex flex-col gap-5") do
              @method_data.each { |m| method_bar_row(m) }
            end
          end
        end
      end
    end

    def method_bar_row(item)
      div do
        div(class: "flex items-center justify-between mb-1.5") do
          div(class: "flex items-center gap-2") do
            span(class: "w-2 h-2 rounded-full flex-shrink-0", style: "background:#{item[:color]}")
            span(class: TYPE_BODY_MD) { plain item[:name] }
          end
          div(class: "flex items-center gap-3") do
            span(class: "#{TYPE_CAPTION} font-semibold tabular-nums") { plain "#{item[:pct]}%" }
            span(class: "#{TYPE_MONO} text-[12px] tabular-nums")      { plain format_money(item[:amount], currency: @fx_currency) }
          end
        end
        # Progress bar
        div(class: "w-full bg-gray-100 rounded-full h-1.5 overflow-hidden") do
          div(class: "h-1.5 rounded-full transition-all",
              style: "width:#{item[:pct]}%;background:#{item[:color]}")
        end
      end
    end

    # ── Review card (ops only) ────────────────────────────────────────────────

    def review_card
      items = review_items
      div(class: "bg-white border border-gray-100 rounded-2xl p-5 flex flex-col justify-between") do
        div do
          card_header("Needs Review", "Items requiring action")

          if items.empty?
            div(class: "mt-4 flex flex-col items-center gap-2 py-6 text-center") do
              div(class: "w-9 h-9 rounded-xl flex items-center justify-center mb-1",
                  style: "background:#{TINT_GREEN}") do
                span(class: "flex w-[17px] h-[17px]", style: "color:#{GREEN}") do
                  render UI::Icon.new(:check_circle, class: "w-full h-full")
                end
              end
              p(class: TYPE_BODY_MD) { plain "All clear" }
              p(class: TYPE_CAPTION) { plain "No items need attention right now." }
            end
          else
            div(class: "mt-2 flex flex-col divide-y divide-gray-50") do
              items.each { |item| review_row(item) }
            end
          end
        end
      end
    end

    def review_items
      [].tap do |list|
        list << { label: "Failed payments",  count: @failed_count,      color: RED,   tint: TINT_RED,   icon: :alert_circle, href: payments_path(status: "failed") } if @failed_count.to_i > 0
        list << { label: "Open disputes",    count: @disputes_count,    color: RED,   tint: TINT_RED,   icon: :flag,   href: disputes_path(tab: "open") }    if @disputes_count.to_i > 0
        list << { label: "Pending payments", count: @pending_count,     color: AMBER, tint: TINT_AMBER, icon: :clock,  href: payments_path(status: "processing") } if @pending_count.to_i > 0
        list << { label: "KYB under review", count: @kyb_pending_count, color: TEAL,  tint: TINT_TEAL,  icon: :shield, href: kyb_reviews_path }                    if @kyb_pending_count.to_i > 0
      end
    end

    def review_row(item)
      a(href: item[:href],
        class: "flex items-center gap-3 py-3 hover:bg-gray-50 -mx-5 px-5 rounded-xl transition-colors no-underline") do
        div(class: "w-8 h-8 rounded-lg flex items-center justify-center flex-shrink-0",
            style: "background:#{item[:tint]}") do
          span(class: "flex w-[14px] h-[14px]", style: "color:#{item[:color]}") do
            render UI::Icon.new(item[:icon], class: "w-full h-full")
          end
        end
        div(class: "flex-1 min-w-0") do
          p(class: TYPE_BODY_MD) { plain item[:label] }
        end
        span(class: "text-[13px] font-bold tabular-nums", style: "color:#{item[:color]}") do
          plain number_with_delimiter(item[:count])
        end
        span(class: "flex w-[13px] h-[13px] text-gray-300 flex-shrink-0") do
          render UI::Icon.new(:chev_right, class: "w-full h-full")
        end
      end
    end

    # ── Activity feed (merchant only) ─────────────────────────────────────────

    def activity_card
      div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden flex flex-col justify-between") do
        div do
          div(class: "flex items-center justify-between px-5 pt-5 pb-0") do
            div do
              p(class: TYPE_TITLE) { plain "Latest Activity" }
              p(class: "#{TYPE_CAPTION} mt-[3px]") { plain "Your most recent transactions" }
            end
            render UI::Button.new(variant: :ghost, href: payments_path) do
              plain "See all"
              span(class: "flex w-[12px] h-[12px]") { render UI::Icon.new(:arrow_right, class: "w-full h-full") }
            end
          end

          if @recent_payments.empty?
            div(class: "flex flex-col items-center gap-2 py-10 text-center px-5",
                id: "payment-feed-empty") do
              p(class: TYPE_BODY_MD) { plain "No payments yet" }
              p(class: TYPE_CAPTION) { plain "Transactions will appear here." }
            end
          end

          div(id: "payment-feed", class: "#{'mt-3 ' unless @recent_payments.empty?}divide-y divide-gray-50",
              data: { controller: "payment-feed", payment_feed_max_value: "6" }) do
            @recent_payments.first(6).each { |pay| feed_row(pay) }
          end

          raw safe(turbo_stream_from(@feed_stream_key)) if @feed_stream_key
        end
      end
    end

    def feed_row(pay)
      render Dashboard::FeedRowComponent.new(payment: pay)
    end

    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    # SHARED PRIMITIVES
    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    def card_header(title, subtitle)
      div(class: "mb-4") do
        p(class: TYPE_TITLE) { plain title }
        p(class: "#{TYPE_CAPTION} mt-[3px]") { plain subtitle }
      end
    end

    def legend_row(item)
      base_cls = "flex items-center justify-between py-2"
      if @is_ops
        a(href:  dashboard_provider_split_path(provider_code: item[:key]),
          class: "#{base_cls} rounded-lg px-2 -mx-2 hover:bg-gray-50 transition-colors cursor-pointer no-underline group",
          data:  { turbo_frame: "drawer-frame" }) do
          legend_row_inner(item, show_chevron: true)
        end
      else
        div(class: base_cls) { legend_row_inner(item) }
      end
    end

    def legend_row_inner(item, show_chevron: false)
      div(class: "flex items-center gap-2 min-w-0") do
        span(class: "w-2 h-2 rounded-full flex-shrink-0", style: "background:#{item[:color]}")
        span(class: "text-[12.5px] font-medium text-gray-700 truncate") { plain item[:name] }
      end
      div(class: "flex items-center gap-3 flex-shrink-0") do
        span(class: "text-[11.5px] font-semibold text-gray-400 tabular-nums") { plain "#{item[:pct]}%" }
        span(class: "#{TYPE_MONO} text-[12px] tabular-nums")                  { plain format_money(item[:amount], currency: @fx_currency) }
        if show_chevron
          span(class: "w-3 h-3 text-gray-300 group-hover:text-gray-500 transition-colors ml-0.5 flex-shrink-0") do
            render UI::Icon.new(:chev, class: "w-full h-full")
          end
        end
      end
    end

    def empty_state(message)
      div(class: "flex items-center justify-center py-10") do
        p(class: TYPE_CAPTION) { plain message }
      end
    end

    def fx_volume_sub
      return nil if @fx_currency == "GHS" || @fx_rate.nil?

      rate       = @fx_rate[:rate].to_f
      return nil if rate.zero?

      converted  = (@volume.to_f / 100.0 * rate)
      sym        = { "USD" => "$", "EUR" => "€", "GBP" => "£" }.fetch(@fx_currency, @fx_currency)
      rate_label = sprintf("%.4f", rate).sub(/0+$/, "")
      "≈ #{sym}#{sprintf('%.2f', converted)} · at GHS #{rate_label}/#{@fx_currency}"
    end

    def prev_volume_label
      return nil if @prev_volume.zero?
      "vs #{format_money(@prev_volume)} prev. period"
    end

    def failed_sub_label
      return nil if @failed_count.to_i.zero?
      "#{number_with_delimiter(@failed_count)} failed this month"
    end

    def disputes_sub_label
      return nil if @disputes_count.to_i.zero?
      "#{number_with_delimiter(@disputes_count)} open dispute#{'s' if @disputes_count != 1}"
    end

    def kyb_sub_label
      return nil if @kyb_pending_count.to_i.zero?
      "#{number_with_delimiter(@kyb_pending_count)} KYB pending review"
    end

    # ── Value helpers ─────────────────────────────────────────────────────────

    def period_display_label
      return PERIOD_LABELS.fetch(@period, "This month") unless @period == "custom"
      return "Custom range" unless @period_from && @period_to

      fmt = @period_from.year == Date.current.year && @period_to.year == Date.current.year ? "%-d %b" : "%-d %b %Y"
      "#{@period_from.strftime(fmt)} – #{@period_to.strftime(fmt)}"
    end

    def format_volume     = format_money(@volume, currency: @fx_currency)
    def format_net_volume = format_money(@net_volume, currency: @fx_currency)
    def rate_label        = @success_rate ? "#{@success_rate}%" : "—"

    def refund_sub_label
      return nil if @refunded_count.zero?
      n = @refunded_count
      "#{format_money(@refunded_volume)} refunded · #{n} refund#{n == 1 ? '' : 's'}"
    end

    def volume_delta
      return nil if @prev_volume.zero?
      ((@volume - @prev_volume).to_f / @prev_volume * 100).round(1)
    end

    def tx_delta
      return nil if @prev_tx_count.zero?
      ((@tx_count - @prev_tx_count).to_f / @prev_tx_count * 100).round(1)
    end
  end
end
