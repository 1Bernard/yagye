# frozen_string_literal: true

module UI
  # Applied-filter chips row rendered above the data table.
  # Each chip shows the filter label + value and an ✕ link that removes just
  # that filter. Ops callers (index_view) pre-compute the remove hrefs to avoid
  # URL manipulation in the component.
  #
  # Usage:
  #   render UI::FilterActiveChips.new(
  #     status:   @status_filter,
  #     method:   @method_filter,
  #     provider: @provider_filter,
  #     from:     @from,
  #     to:       @to,
  #     vqb_conditions: @filters_conditions,
  #     remove_hrefs: {
  #       status:   payments_path(...),
  #       method:   payments_path(...),
  #       provider: payments_path(...),
  #       date:     payments_path(...),
  #       advanced: payments_path(...),
  #       clear:    payments_path(q: @query)
  #     }
  #   )
  class FilterActiveChips < ApplicationComponent
    include UI::Theme

    STATUS_LABELS   = Payments::FilterView::STATUSES.to_h { |l, v| [v, l] }.freeze
    METHOD_LABELS   = Payments::FilterView::METHODS.to_h  { |l, v, *| [v, l] }.freeze
    PROVIDER_LABELS = Payments::FilterView::PROVIDERS.to_h { |l, v| [v, l] }.freeze
    CURRENCY_LABELS = Payments::FilterView::CURRENCIES.to_h { |l, v| [v, l] }.freeze
    RISK_LABELS     = { "allow" => "Allowed", "review" => "Under review", "block" => "Flagged" }.freeze

    def initialize(status: nil, method: nil, provider: nil, from: nil, to: nil,
                   date_op: nil, date_last_n: nil, date_last_unit: nil,
                   currency: nil, risk: nil, amount_min: nil, amount_max: nil,
                   reason: nil, vqb_conditions: [], remove_hrefs: {},
                   chips: nil, clear_path: nil)
      @chips        = chips
      @clear_path   = clear_path
      @status         = status
      @method         = method
      @provider       = provider
      @from           = from
      @to             = to
      @date_op        = date_op
      @date_last_n    = date_last_n
      @date_last_unit = date_last_unit
      @currency       = currency
      @risk           = risk
      @amount_min     = amount_min
      @amount_max     = amount_max
      @reason         = reason
      @vqb_conditions = Array(vqb_conditions).reject { |c| c["field"].blank? && c[:field].blank? }
      @remove_hrefs   = remove_hrefs
    end

    def view_template
      return render_simple_chips if @chips

      chips = collect_chips
      return if chips.empty?

      div(class: "flex items-center flex-wrap gap-2 px-5 py-2.5 border-b border-gray-100") do
        chips.each { |chip| render_chip(chip) }
        a(href: @remove_hrefs[:clear].to_s,
          class: "text-[11.5px] text-gray-400 hover:text-gray-600 transition-colors ml-1") do
          plain "Clear all"
        end
      end
    end

    private

    def render_simple_chips
      return if @chips.empty?

      div(class: "flex items-center flex-wrap gap-2 px-5 py-2.5 border-b border-gray-100") do
        @chips.each do |chip|
          div(class: "inline-flex items-center gap-[5px] px-2.5 py-[3px] rounded-full " \
                     "bg-indigo-50 border border-indigo-100 text-[11.5px] text-indigo-700") do
            span(class: "font-medium") { plain chip[:label] }
            span(class: "text-indigo-500") { plain ":" }
            span { plain chip[:value].to_s }
            a(href: chip[:remove_path].to_s,
              class: "ml-[1px] text-indigo-400 hover:text-indigo-700 transition-colors no-underline leading-none") do
              plain "×"
            end
          end
        end
        if @clear_path.present?
          a(href: @clear_path.to_s,
            class: "text-[11.5px] text-gray-400 hover:text-gray-600 transition-colors ml-1") do
            plain "Clear all"
          end
        end
      end
    end

    def collect_chips
      chips = []
      chips << { label: "Status",   value: STATUS_LABELS[@status] || @status,     key: :status   } if @status.present?
      chips << { label: "Method",   value: METHOD_LABELS[@method] || @method,     key: :method   } if @method.present?
      chips << { label: "Provider", value: PROVIDER_LABELS[@provider] || @provider, key: :provider } if @provider.present?
      chips << { label: "Date",     value: date_value,                             key: :date     } if date_active?
      chips << { label: "Currency", value: CURRENCY_LABELS[@currency] || @currency, key: :currency } if @currency.present?
      chips << { label: "Risk",     value: RISK_LABELS[@risk] || @risk,           key: :risk     } if @risk.present?
      chips << { label: "Amount",   value: amount_value,                           key: :amount   } if @amount_min.present? || @amount_max.present?
      chips << { label: "Reason",   value: @reason.to_s.humanize,                 key: :reason   } if @reason.present?
      if @vqb_conditions.any?
        n = @vqb_conditions.size
        chips << { label: "Advanced", value: "#{n} condition#{n == 1 ? '' : 's'}", key: :advanced }
      end
      chips
    end

    def render_chip(chip)
      href = @remove_hrefs[chip[:key]].to_s
      div(class: "inline-flex items-center gap-0.5 h-[26px] pl-2.5 pr-1.5 rounded-full " \
                 "border border-gray-200 bg-white text-[12px] text-gray-700 max-w-[260px]") do
        span(class: "text-gray-400 font-normal shrink-0") { plain "#{chip[:label]}:" }
        span(class: "font-medium ml-1 truncate") { plain chip[:value] }
        a(href: href,
          class: "ml-1.5 flex w-3 h-3 text-gray-400 hover:text-gray-600 transition-colors flex-shrink-0") do
          render UI::Icon.new(:x, class: "w-full h-full")
        end
      end
    end

    def date_active?
      @date_op == "last" ? @date_last_n.present? : (@from.present? || @to.present?)
    end

    def date_value
      case @date_op
      when "last"
        unit = @date_last_unit.presence || "days"
        n    = @date_last_n.to_i
        "Last #{n} #{n == 1 ? unit.delete_suffix("s") : unit}"
      when "on_or_after"
        "From #{fmt_date(@from)}"
      when "before_or_on"
        "Until #{fmt_date(@to)}"
      else
        parts = []
        parts << fmt_date(@from) if @from.present?
        parts << fmt_date(@to)   if @to.present?
        parts.join(" → ")
      end
    end

    def amount_value
      ccy = @currency.presence || "GHS"
      if @amount_min.present? && @amount_max.present?
        "#{ccy} #{@amount_min} – #{@amount_max}"
      elsif @amount_min.present?
        "≥ #{ccy} #{@amount_min}"
      else
        "≤ #{ccy} #{@amount_max}"
      end
    end

    def fmt_date(str)
      return str if str.blank?
      Date.parse(str).strftime("%-d %b %Y")
    rescue ArgumentError
      str
    end
  end
end
