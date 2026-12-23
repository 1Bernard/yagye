# frozen_string_literal: true

module Payments
  module Disbursements
    class ShowView < ApplicationComponent
      include UI::Theme

      def initialize(disbursement:)
        @disbursement = disbursement
      end

      def view_template
        ref = @disbursement.payout_code.first(16)
        render Layout::Shell.new(
          active_nav:  :disbursements,
          title:       ref,
          breadcrumbs: [
            { label: "Disbursements", href: disbursements_path },
            { label: ref }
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
        end
      end

      def right_column
        div(class: "flex flex-col gap-5") do
          state_card
          awaiting_funds_card if @disbursement.state == "awaiting_funds"
          failure_card        if %w[failed returned].include?(@disbursement.state)
        end
      end

      def hero_card
        div(class: "#{SURFACE_CARD} px-8 py-7") do
          div(class: "flex items-start justify-between mb-5") do
            div do
              p(class: "#{TYPE_CAPTION} mb-1") { plain "Amount disbursed" }
              p(class: "#{TYPE_AMOUNT} text-gray-900") { plain @disbursement.formatted_amount }
            end
            render UI::StatusBadge.new(status: @disbursement.state)
          end
          div(class: "grid grid-cols-3 gap-[1px] bg-gray-100 rounded-xl overflow-hidden") do
            meta_cell("Recipient",    @disbursement.recipient_name.to_s.presence || "—")
            meta_cell("Scheduled",    fmt_date(@disbursement.scheduled_for))
            meta_cell("Mode",         @disbursement.mode&.capitalize || "—")
          end
        end
      end

      def details_card
        render UI::Card.new do |c|
          c.header("Disbursement details")
          c.body(padding: false) do
            render UI::DetailList.new do |list|
              list.row("Reference",   @disbursement.payout_code, mono: true)
              list.row("Recipient",   @disbursement.recipient_name.to_s.presence || "—")
              list.row("Amount",      @disbursement.formatted_amount)
              list.row("Fee") do
                if @disbursement.fee_amount > 0
                  span(class: "text-sm text-gray-900") { plain @disbursement.formatted_fee_amount }
                else
                  plain "—"
                end
              end
              list.row("Currency",    @disbursement.currency)
              list.row("Account type") do
                kind = @disbursement.destination_type
                lbl  = kind == "bank" ? "Bank" : "Mobile Money"
                cls  = kind == "bank" ? STATUS_NEUTRAL : STATUS_INFO
                span(class: "#{cls} #{BADGE}") { plain lbl }
              end
              list.row("Status")     { render UI::StatusBadge.new(status: @disbursement.state) }
              list.row("Scheduled",  fmt_date(@disbursement.scheduled_for))
              list.row("Last event", fmt_datetime_utc(@disbursement.last_applied_at))
            end
          end
        end
      end

      def state_card
        s = @disbursement.state
        validated  = %w[validating awaiting_funds reserving submitted paid].include?(s)
        submitted  = %w[submitted paid].include?(s)

        steps = []
        steps << { label: "Scheduled",      status: :done }
        steps << { label: "Validating",     status: validated  ? :done    : :pending }
        steps << { label: "Awaiting funds", status: :waiting }   if s == "awaiting_funds"
        steps << { label: "Submitted",      status: submitted  ? :done    : :pending }
        steps << { label: "Paid",           status: s == "paid" ? :done   : :pending }

        render UI::Card.new do |c|
          c.header("Status")
          c.body do
            div(class: "flex flex-col gap-3") do
              steps.each { |step| state_step(step) }
            end
          end
        end
      end

      def state_step(step)
        div(class: "flex items-center gap-3") do
          case step[:status]
          when :done
            span(class: "w-5 h-5 rounded-full bg-green-500 flex items-center justify-center flex-shrink-0") do
              render UI::Icon.new(:check, class: "w-3 h-3 text-white")
            end
          when :waiting
            span(class: "w-5 h-5 rounded-full flex items-center justify-center flex-shrink-0",
                 style: "background:#{TINT_AMBER};border:2px solid #{AMBER}") do
              span(class: "w-2 h-2 rounded-full", style: "background:#{AMBER}")
            end
          else
            span(class: "w-5 h-5 rounded-full border-2 border-gray-200 flex-shrink-0")
          end
          span(class: "#{TYPE_BODY_MD} #{step[:status] == :pending ? 'text-gray-400' : 'text-gray-900'}") do
            plain step[:label]
          end
        end
      end

      def awaiting_funds_card
        render UI::Card.new do |c|
          c.header("Waiting for funds")
          c.body do
            div(class: "border-l-2 pl-4 py-0.5", style: "border-color:#{AMBER}") do
              p(class: TYPE_BODY_MD) do
                plain "Your available balance was insufficient when this disbursement was submitted. "
                plain "It will be retried automatically after your next payment settles."
              end
            end
          end
        end
      end

      def failure_card
        render UI::Card.new do |c|
          c.header("Failure details")
          c.body do
            p(class: TYPE_BODY_MD) do
              plain "Failure code: "
              span(class: "font-mono text-red-600") { plain @disbursement.failure_code || "unknown" }
            end
          end
        end
      end
    end
  end
end
