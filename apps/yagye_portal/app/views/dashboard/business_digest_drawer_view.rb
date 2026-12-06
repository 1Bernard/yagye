# frozen_string_literal: true

module Dashboard
  class BusinessDigestDrawerView < ApplicationComponent
    include UI::Theme

    def initialize(advisory:)
      @advisory = advisory
    end

    def view_template
      turbo_frame_tag "drawer-frame" do
        div(class: DRAWER_HEAD) do
          div do
            p(class: TYPE_TITLE) { plain "Business Digest" }
            p(class: "#{TYPE_CAPTION} mt-[3px]") { plain week_range }
          end
          button(type: "button", class: XBTN,
                 data: { action: "click->drawer#close" }) { plain "✕" }
        end

        div(class: "flex-1 overflow-y-auto") do
          insight_section
          stats_section
          week_on_week_section
          peak_section
          customer_section
          provider_section
        end
      end
    end

    private

    def week_range
      "#{@advisory.week_start.strftime('%-d %b')} – #{@advisory.week_end.strftime('%-d %b')}"
    end

    # ── Insight callout ───────────────────────────────────────────────────────

    def insight_section
      return unless @advisory.insight_text.present?

      div(class: "px-5 py-5 border-b border-gray-100") do
        div(class: "rounded-xl p-4",
            style: "background:#{TINT_BRAND};border:1px solid rgba(61,71,245,0.12)") do
          p(class: "text-[13px] font-medium leading-relaxed", style: "color:#{BRAND_DARK}") do
            plain @advisory.insight_text
          end
        end
      end
    end

    # ── Summary stats grid ────────────────────────────────────────────────────

    def stats_section
      total_rev  = @advisory.total_revenue_minor
      pay_count  = @advisory.payment_count.to_i
      suc_rate   = @advisory.success_rate

      div(class: "px-5 py-5 border-b border-gray-100") do
        div(class: "grid grid-cols-3 gap-[1px] bg-gray-100 rounded-xl overflow-hidden") do
          headline_stat("Revenue",   format_money(total_rev),                              :trending_up)
          headline_stat("Payments",  number_with_delimiter(pay_count),                     :layers)
          headline_stat("Success",   suc_rate ? "#{(suc_rate.to_f * 100).round(1)}%" : "—", :check_circle)
        end
      end
    end

    def headline_stat(label, value, icon)
      div(class: "bg-white px-3.5 py-3 flex items-center gap-2.5") do
        div(class: "w-7 h-7 rounded-[8px] bg-gray-100 border border-gray-200 " \
                   "flex items-center justify-center flex-shrink-0") do
          span(class: "flex w-3 h-3 text-gray-400") do
            render UI::Icon.new(icon, class: "w-full h-full")
          end
        end
        div do
          p(class: "text-[9.5px] font-semibold text-gray-400 uppercase tracking-widest mb-[2px]") { plain label }
          p(class: "text-[12.5px] font-bold text-gray-900 tabular-nums leading-none") { plain value }
        end
      end
    end

    # ── Week-on-week ──────────────────────────────────────────────────────────

    def week_on_week_section
      rev_delta = @advisory.revenue_delta_pct
      pay_delta = @advisory.payment_delta_pct
      return if rev_delta.nil? && pay_delta.nil?

      div(class: "px-5 py-5 border-b border-gray-100") do
        p(class: TYPE_MICRO) { plain "Week on week" }
        div(class: "mt-3 flex flex-col gap-3") do
          week_delta_row("Revenue",  format_money(@advisory.prev_revenue_minor), rev_delta) if rev_delta
          week_delta_row("Payments", number_with_delimiter(@advisory.prev_payment_count.to_i), pay_delta) if pay_delta
        end
      end
    end

    def week_delta_row(label, prev_value, delta)
      pos = delta.to_f >= 0
      div(class: "flex items-center justify-between") do
        p(class: "text-[12.5px] font-medium text-gray-700") { plain label }
        div(class: "flex items-center gap-2.5") do
          p(class: TYPE_CAPTION) { plain "prev. #{prev_value}" }
          span(class: "inline-flex items-center text-[11px] font-semibold px-2 py-[2px] rounded-md tabular-nums",
               style: "color:#{pos ? GREEN : RED};background:#{pos ? TINT_GREEN : TINT_RED}") do
            plain "#{pos ? '+' : ''}#{delta.to_f.round(1)}%"
          end
        end
      end
    end

    # ── Peak trading time ─────────────────────────────────────────────────────

    def peak_section
      return unless @advisory.peak_day_name.present?

      div(class: "px-5 py-5 border-b border-gray-100") do
        p(class: TYPE_MICRO) { plain "Peak trading time" }
        div(class: "mt-3 flex items-center gap-3") do
          div(class: "w-7 h-7 rounded-[8px] bg-gray-100 border border-gray-200 flex items-center justify-center flex-shrink-0") do
            span(class: "flex w-3 h-3 text-gray-400") { render UI::Icon.new(:clock, class: "w-full h-full") }
          end
          div do
            p(class: "text-[13px] font-semibold text-gray-900") do
              plain "#{@advisory.peak_day_name}s around #{@advisory.peak_hour_label}"
            end
            p(class: "#{TYPE_CAPTION} mt-[2px]") { plain "Your busiest hour of the week (live payments)" }
          end
        end
      end
    end

    # ── Customer signals ──────────────────────────────────────────────────────

    def customer_section
      new_c  = @advisory.new_customer_count.to_i
      ret_c  = @advisory.returning_customer_count.to_i
      lap_c  = @advisory.lapsed_customer_count.to_i
      return if new_c.zero? && ret_c.zero? && lap_c.zero?

      div(class: "px-5 py-5 border-b border-gray-100") do
        p(class: TYPE_MICRO) { plain "Customer signals" }
        div(class: "mt-3 grid grid-cols-3 gap-[1px] bg-gray-100 rounded-xl overflow-hidden") do
          customer_cell("New",        new_c, GREEN,  TINT_GREEN)
          customer_cell("Returning",  ret_c, BRAND,  TINT_BRAND)
          customer_cell("Lapsed",     lap_c, lap_c > 0 ? AMBER : "#6B7280",
                                             lap_c > 0 ? TINT_AMBER : "#F3F4F6")
        end
        if lap_c > 0
          div(class: "mt-3 rounded-xl px-3.5 py-3",
              style: "background:#{TINT_AMBER};border:1px solid rgba(217,119,6,0.12)") do
            p(class: "text-[12px] font-medium leading-relaxed", style: "color:#{AMBER}") do
              plain "#{lap_c} regular#{'s' if lap_c != 1} who bought 2+ times in the past 4 weeks " \
                    "didn't transact this week. Consider a reactivation offer."
            end
          end
        end
      end
    end

    def customer_cell(label, count, color, bg)
      div(class: "bg-white px-3.5 py-3") do
        p(class: "text-[9.5px] font-semibold text-gray-400 uppercase tracking-widest mb-[2px]") { plain label }
        p(class: "text-[14px] font-extrabold tabular-nums", style: "color:#{color}") do
          plain number_with_delimiter(count)
        end
        p(class: "text-[9.5px] text-gray-400 mt-[1px]") { plain "customers" }
      end
    end

    # ── Provider breakdown ────────────────────────────────────────────────────

    def provider_section
      mtn_pct  = ((@advisory.mtn_share || 0).to_f * 100).round(0).to_i
      at_pct   = ((@advisory.airteltigo_share || 0).to_f * 100).round(0).to_i
      other_pct = [ 100 - mtn_pct - at_pct, 0 ].max
      return if mtn_pct.zero? && at_pct.zero?

      div(class: "px-5 py-5") do
        p(class: TYPE_MICRO) { plain "Provider mix (by payment count)" }
        div(class: "mt-3 flex flex-col gap-3.5") do
          provider_bar_row("MTN MoMo",   mtn_pct,   "#F5A524")
          provider_bar_row("AirtelTigo", at_pct,    "#E83737")
          provider_bar_row("Other",      other_pct, "#9CA3AF") if other_pct > 0
        end
      end
    end

    def provider_bar_row(name, pct, color)
      div do
        div(class: "flex items-center justify-between mb-1.5") do
          div(class: "flex items-center gap-2") do
            span(class: "w-2 h-2 rounded-full flex-shrink-0", style: "background:#{color}")
            p(class: "text-[12.5px] font-medium text-gray-700") { plain name }
          end
          p(class: "#{TYPE_CAPTION} font-semibold tabular-nums") { plain "#{pct}%" }
        end
        div(class: "bg-gray-100 rounded-full", style: "height:4px") do
          div(class: "rounded-full h-full", style: "width:#{pct}%;background:#{color}")
        end
      end
    end
  end
end
