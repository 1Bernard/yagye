# frozen_string_literal: true

module Payments
  module Payouts
    class ShowView < ApplicationComponent
      include UI::Theme

      def initialize(payout:, payments: [])
        @payout   = payout
        @payments = payments
      end

      def view_template
        render Layout::Shell.new(
          active_nav: :payouts,
          title:      @payout.settlement_code.first(16),
          breadcrumbs: [
            { label: "Payouts", href: payouts_path },
            { label: @payout.settlement_code.first(16) }
          ]
        ) do
          render UI::Grid.new(columns: :sidebar) do
            left_column
            right_column
          end
        end
      end

      private

      def left_column
        div(class: "flex flex-col gap-5") do
          hero_card
          details_card
          payments_card
        end
      end

      def right_column
        div(class: "flex flex-col gap-5") do
          state_card
          failure_card if %w[dispatch_rejected failed].include?(@payout.state)
        end
      end

      def hero_card
        div(class: "#{SURFACE_CARD} px-8 py-7") do
          div(class: "flex items-start justify-between mb-5") do
            div do
              p(class: "#{TYPE_CAPTION} mb-1") { plain "Net amount paid out" }
              p(class: "#{TYPE_AMOUNT} text-gray-900") { plain @payout.formatted_expected_net }
            end
            render UI::StatusBadge.new(status: @payout.state)
          end
          div(class: "grid grid-cols-3 gap-[1px] bg-gray-100 rounded-xl overflow-hidden") do
            meta_cell("Period",     @payout.period_label)
            meta_cell("Dispatched", @payout.bank_dispatched_at ? fmt_date(@payout.bank_dispatched_at) : "—")
            meta_cell("Mode",       @payout.mode&.capitalize || "—")
          end
        end
      end

      def details_card
        render UI::Card.new do |c|
          c.header("Payout details")
          c.body(padding: false) do
            render UI::DetailList.new do |list|
              list.row("Settlement ref",  @payout.settlement_code, mono: true)
              list.row("Period",          @payout.period_label)
              list.row("Net amount",      @payout.formatted_expected_net)
              list.row("Gross amount",    @payout.formatted_gross_amount)
              list.row("Platform fees",   @payout.formatted_platform_fees)
              list.row("Currency",        @payout.currency)
              list.row("Status")          { render UI::StatusBadge.new(status: @payout.state) }
              list.row("Dispatch ref",    @payout.bank_dispatch_ref || "—", mono: true)
              list.row("Dispatched at",   @payout.bank_dispatched_at ? fmt_datetime(@payout.bank_dispatched_at) : "—")
              list.row("Last updated",    fmt_datetime_utc(@payout.last_applied_at))
            end
          end
        end
      end

      def payments_card
        loaded = @payments.to_a
        count  = loaded.size

        render UI::Card.new do |c|
          c.header("Payments in this period (#{count})")
          c.body(padding: false) do
            if count.zero?
              div(class: "px-5 py-6 text-center") do
                p(class: TYPE_CAPTION) { plain "No payments found for this settlement period." }
              end
            else
              loaded.each do |p|
                payment_row(p)
              end
            end
          end
        end
      end

      def payment_row(p)
        status_color = case p.status
        when "paid"              then GREEN
        when "refunded",
             "partially_refunded" then PURPLE
        else                          AMBER
        end

        div(class: "flex items-center justify-between gap-3 px-5 py-3 border-b border-gray-50 last:border-0 hover:bg-gray-50 transition-colors") do
          div(class: "flex items-center gap-3 min-w-0") do
            span(class: "w-[7px] h-[7px] rounded-full flex-shrink-0",
                 style: "background:#{status_color}")
            div(class: "min-w-0") do
              p(class: "text-[13px] font-medium text-gray-800 truncate leading-snug") do
                plain p.reference.presence || p.method_label
              end
              p(class: "#{TYPE_CAPTION} truncate mt-[1px]") do
                detail = [p.method_label, p.customer_display].reject { |x| x == "—" || x.blank? }.uniq.join(" · ")
                plain detail.presence || p.method_label
              end
            end
          end
          div(class: "text-right flex-shrink-0") do
            p(class: "text-[13px] font-semibold text-gray-900 tabular-nums leading-snug") do
              plain p.formatted_amount
            end
            p(class: TYPE_CAPTION) do
              plain p.paid_at ? fmt_date(p.paid_at) : "—"
            end
          end
        end
      end

      def state_card
        render UI::Card.new do |c|
          c.header("Payout timeline")
          c.body do
            state_steps.each_with_index do |(label, done), i|
              state_step(label, done, last: i == state_steps.length - 1)
            end
          end
        end
      end

      def state_step(label, done, last: false)
        color = done ? GREEN : BORDER
        div(class: "flex gap-3") do
          div(class: "flex flex-col items-center flex-shrink-0") do
            div(class: "w-[10px] h-[10px] rounded-full flex-shrink-0 mt-[3px]", style: "background:#{color}")
            div(class: "w-[1px] flex-1 bg-gray-100 mt-1") unless last
          end
          div(class: last ? "" : "pb-[14px]") do
            p(class: (done ? TYPE_BODY_MD : TYPE_CAPTION)) { plain label }
          end
        end
      end

      def state_steps
        current = @payout.state
        order   = %w[settled awaiting_approval dispatched reconciled]
        order.map { |s| [ STATE_LABELS.fetch(s, s.humanize), reached?(current, s, order) ] }
      end

      STATE_LABELS = {
        "settled"           => "Funds ready for dispatch",
        "awaiting_approval" => "Pending ops approval",
        "dispatched"        => "Sent to bank account",
        "reconciled"        => "Receipt confirmed"
      }.freeze

      def reached?(current, step, order)
        order.index(current).to_i >= order.index(step).to_i
      end

      def failure_card
        div(class: "bg-white border border-red-200 rounded-2xl overflow-hidden") do
          div(class: "flex items-center gap-2 px-5 py-[14px] bg-red-50 border-b border-red-100") do
            span(class: "flex w-4 h-4 text-red-500 flex-shrink-0") do
              render UI::Icon.new(:alert_circle, class: "w-full h-full")
            end
            p(class: "text-[13px] font-semibold text-red-700") do
              plain @payout.state == "dispatch_rejected" ? "Dispatch rejected by ops" : "Payout failed"
            end
          end
          div(class: "px-5 py-4") do
            p(class: "text-[13px] text-gray-700 leading-relaxed") do
              if @payout.dispatch_rejection_reason.present?
                plain @payout.dispatch_rejection_reason
              else
                plain "Contact support and quote the settlement reference below."
              end
            end
            div(class: "pt-3 border-t border-gray-100 mt-3") do
              p(class: TYPE_CAPTION) { plain "Settlement ref" }
              p(class: "#{TYPE_MONO} mt-0.5 text-[12px]") { plain @payout.settlement_code }
            end
          end
        end
      end
    end
  end
end
