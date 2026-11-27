# frozen_string_literal: true

module Dashboard
  class FeedRowComponent < ApplicationComponent
    include UI::Theme

    def initialize(payment:)
      @payment = payment
    end

    def view_template
      dot_color = case @payment.status
      when "paid"     then GREEN
      when "failed"   then RED
      when "refunded" then PURPLE
      else                 AMBER
      end

      primary_label   = @payment.reference.presence || @payment.provider_label.presence || @payment.method_label
      secondary_label = if @payment.customer_display != "—"
        @payment.reference.present? ? "#{@payment.provider_label} · #{@payment.customer_display}" : @payment.customer_display
      else
        @payment.method_label
      end

      div(class: "flex items-center justify-between gap-3 px-5 py-3 hover:bg-gray-50 transition-colors") do
        div(class: "flex items-center gap-3 min-w-0") do
          span(class: "w-[7px] h-[7px] rounded-full flex-shrink-0",
               style: "background:#{dot_color}")
          div(class: "min-w-0") do
            p(class: "text-[13px] font-medium text-gray-800 truncate leading-snug") do
              plain primary_label.to_s
            end
            p(class: "#{TYPE_CAPTION} truncate mt-[1px]") do
              plain secondary_label.to_s
            end
          end
        end

        div(class: "text-right flex-shrink-0") do
          p(class: "text-[13px] font-semibold text-gray-900 tabular-nums leading-snug") do
            plain @payment.formatted_amount
          end
          p(class: TYPE_CAPTION) { plain time_ago(@payment.created_at) }
        end
      end
    end

    private

    def time_ago(time)
      return "—" unless time
      diff = Time.current - time
      case diff
      when 0..59        then "just now"
      when 60..3599     then "#{(diff / 60).to_i}m ago"
      when 3600..86_399 then "#{(diff / 3600).to_i}h ago"
      else                   time.strftime("%-d %b")
      end
    end
  end
end
