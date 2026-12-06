# frozen_string_literal: true

module Dashboard
  class BusinessDigestComponent < ApplicationComponent
    include UI::Theme

    def initialize(advisory:, mode:)
      @advisory = advisory
      @mode     = mode
    end

    def view_template
      div(class: "bg-white border border-gray-100 rounded-2xl p-5 flex flex-col justify-between") do
        case digest_state
        when :full        then full_digest
        when :coming_soon then coming_soon_state
        when :locked      then locked_state
        end
      end
    end

    private

    def digest_state
      if live_mode?
        return :full if @advisory&.enough_live_weeks? && @advisory&.insight_text.present?
        :coming_soon
      else
        return :full if @advisory&.insight_text.present?
        :locked
      end
    end

    def live_mode?  = @mode == "live"
    def simulated?  = !live_mode? && @advisory&.insight_text.present?

    def week_range
      return nil unless @advisory
      "#{@advisory.week_start.strftime('%-d %b')} – #{@advisory.week_end.strftime('%-d %b')}"
    end

    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    # FULL DIGEST
    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    def full_digest
      div do
        digest_card_header(subtitle: simulated? ? nil : week_range, simulated: simulated?)
        insight_callout(@advisory.insight_text)
        full_stat_grid
        signal_rows
      end
      digest_footer
    end

    def full_stat_grid
      rev_delta = @advisory.revenue_delta_pct
      pay_delta = @advisory.payment_delta_pct

      div(class: "grid grid-cols-3 gap-[1px] bg-gray-100 rounded-xl overflow-hidden mb-4") do
        stat_cell("Revenue",  format_money(@advisory.total_revenue_minor), delta: rev_delta)
        stat_cell("Payments", number_with_delimiter(@advisory.payment_count), delta: pay_delta)
        stat_cell("Success",  success_rate_label)
      end
    end

    def stat_cell(label, value, delta: nil)
      div(class: "bg-white px-3 py-3") do
        p(class: "text-[9.5px] font-semibold text-gray-400 uppercase tracking-widest mb-[2px]") { plain label }
        p(class: "text-[12.5px] font-bold text-gray-900 tabular-nums leading-tight") { plain value }
        if delta
          pos = delta.to_f >= 0
          p(class: "text-[10px] font-semibold tabular-nums mt-[2px]",
            style: "color:#{pos ? GREEN : RED}") do
            plain "#{pos ? '▲' : '▼'} #{delta.to_f.abs.round(1)}%"
          end
        end
      end
    end

    def signal_rows
      div(class: "flex flex-col gap-2.5 mb-4") do
        # Peak time
        signal_row do
          icon_pip(:clock)
          p(class: TYPE_BODY_MD) { plain "Peak: #{@advisory.peak_day_name} around #{@advisory.peak_hour_label}" }
        end

        # Lapsed customers alert
        if @advisory.lapsed_customer_count.to_i > 0
          n = @advisory.lapsed_customer_count
          div(class: "flex items-center justify-between gap-2") do
            signal_row do
              icon_pip(:users)
              p(class: TYPE_BODY_MD) do
                plain "#{n} regular#{'s' if n != 1} quiet this week"
              end
            end
            span(class: "text-[11px] font-semibold px-2 py-[2px] rounded-md flex-shrink-0",
                 style: "color:#{AMBER};background:#{TINT_AMBER}") { plain "Lapsed" }
          end
        end

        # MTN MoMo share bar
        mtn_pct = ((@advisory.mtn_share || 0).to_f * 100).round(0).to_i
        div do
          div(class: "flex items-center justify-between mb-1.5") do
            signal_row { icon_pip(:smartphone); p(class: TYPE_BODY_MD) { plain "MTN MoMo share" } }
            p(class: "#{TYPE_CAPTION} font-semibold tabular-nums") { plain "#{mtn_pct}%" }
          end
          div(class: "ml-[22px] bg-gray-100 rounded-full", style: "height:3px") do
            div(class: "rounded-full h-full", style: "width:#{mtn_pct}%;background:#{BRAND}")
          end
        end
      end
    end

    def signal_row(&)
      div(class: "flex items-center gap-2", &)
    end

    def icon_pip(name)
      span(class: "flex w-[14px] h-[14px] text-gray-400 flex-shrink-0") do
        render UI::Icon.new(name, class: "w-full h-full")
      end
    end

    def digest_footer
      div(class: "pt-3.5 border-t border-gray-100 flex items-center justify-between gap-2") do
        p(class: TYPE_CAPTION) { plain "Updated #{@advisory.week_end.strftime('%a, %-d %b')}" }
        a(href: dashboard_business_digest_path,
          class: "flex items-center gap-1 no-underline text-[12.5px] font-semibold flex-shrink-0 hover:opacity-75 transition-opacity",
          style: "color:#{BRAND}",
          data:  { turbo_frame: "drawer-frame" }) do
          plain "Full report"
          span(class: "flex w-3 h-3") { render UI::Icon.new(:chev_right, class: "w-full h-full") }
        end
      end
    end

    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    # COMING SOON
    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    def coming_soon_state
      div do
        digest_card_header
        div(class: "rounded-xl p-4 mb-4 bg-gray-50 border border-gray-100") do
          p(class: "text-[13px] font-medium text-gray-700 leading-relaxed") do
            plain "Your first digest arrives after two full trading weeks on live mode."
          end
          p(class: "#{TYPE_CAPTION} mt-1.5") do
            plain "Insights are generated every Monday for the previous week."
          end
        end

        div do
          div(class: "flex items-center justify-between mb-1.5") do
            p(class: TYPE_MICRO) { plain "Progress" }
            p(class: TYPE_MICRO) { plain "0 of 2 weeks" }
          end
          div(class: "bg-gray-100 rounded-full", style: "height:4px") do
            div(class: "rounded-full h-full", style: "width:0%;background:#{BRAND}")
          end
        end
      end

      div(class: "pt-3.5 border-t border-gray-100 mt-4") do
        p(class: TYPE_CAPTION) { plain "Insight unlocks after week 2 on live mode." }
      end
    end

    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    # LOCKED (sandbox / simulation)
    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    def locked_state
      div do
        div(class: "flex items-start justify-between gap-2 mb-4") do
          div do
            div(class: "flex items-center gap-2 mb-[3px]") do
              span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
                render UI::Icon.new(:sparkles, class: "w-full h-full")
              end
              p(class: TYPE_TITLE) { plain "Business Digest" }
            end
            p(class: "#{TYPE_CAPTION} mt-[2px]") { plain "Your weekly performance insight" }
          end
          span(class: "flex-shrink-0 text-[10.5px] font-bold px-2.5 py-1 rounded-full whitespace-nowrap",
               style: "color:#{BRAND};background:#{TINT_BRAND}") { plain "Live only" }
        end

        div(class: "grid grid-cols-3 gap-[1px] bg-gray-100 rounded-xl overflow-hidden mb-5 opacity-25 select-none pointer-events-none blur-[2px]") do
          locked_mock_cell("Revenue",  "GHS 12,480")
          locked_mock_cell("Payments", "94")
          locked_mock_cell("Success",  "97.8%")
        end

        div(class: "py-2 text-center") do
          p(class: "text-[13px] font-medium text-gray-500") do
            plain "Go live to unlock your business digest."
          end
        end
      end

      div(class: "pt-3.5 border-t border-gray-100 mt-2") do
        p(class: TYPE_CAPTION) { plain "Available in live mode only." }
      end
    end

    def locked_mock_cell(label, value)
      div(class: "bg-white px-3 py-3") do
        p(class: "text-[9.5px] font-semibold text-gray-400 uppercase tracking-widest mb-[2px]") { plain label }
        p(class: "text-[12.5px] font-bold text-gray-900 tabular-nums") { plain value }
      end
    end

    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    # SHARED HELPERS
    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    def digest_card_header(subtitle: nil, simulated: false)
      div(class: "flex items-start justify-between gap-2 mb-3.5") do
        div do
          div(class: "flex items-center gap-2 mb-[3px]") do
            span(class: "flex w-[13px] h-[13px] flex-shrink-0", style: "color:#{BRAND}") do
              render UI::Icon.new(:sparkles, class: "w-full h-full")
            end
            p(class: TYPE_TITLE) { plain "Business Digest" }
          end
          p(class: "#{TYPE_CAPTION} mt-[2px]") { plain "Your weekly performance insight" }
        end
        if simulated
          span(class: "flex-shrink-0 text-[10.5px] font-bold px-2.5 py-1 rounded-full whitespace-nowrap",
               style: "color:#{AMBER};background:#{TINT_AMBER}") { plain "Simulated data" }
        elsif subtitle
          span(class: "#{TYPE_CAPTION} flex-shrink-0 mt-0.5") { plain subtitle }
        end
      end
    end

    def insight_callout(text)
      div(class: "rounded-xl p-3.5 mb-4",
          style: "background:#{TINT_BRAND};border:1px solid rgba(61,71,245,0.12)") do
        p(class: "text-[12.5px] font-medium leading-relaxed",
          style: "color:#2D35B8") { plain text }
        if simulated?
          p(class: "text-[11px] mt-2 leading-relaxed", style: "color:#6B7280") do
            plain "Based on your test transactions — insights update with real customer data after you go live."
          end
        end
      end
    end

    def success_rate_label
      return "—" unless @advisory.success_rate
      "#{(@advisory.success_rate.to_f * 100).round(1)}%"
    end
  end
end
