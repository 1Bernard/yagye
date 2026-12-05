# frozen_string_literal: true

class ApplicationComponent < Phlex::HTML
  include Phlex::Rails::Helpers::Routes
  include Phlex::Rails::Helpers::ContentFor
  include Phlex::Rails::Helpers::LinkTo

  register_value_helper :policy
  register_value_helper :policy_scope
  register_value_helper :flash
  register_value_helper :params
  register_value_helper :request
  register_value_helper :current_user
  register_value_helper :kyb_banner_progress
  register_value_helper :setup_guide_progress
  register_value_helper :form_authenticity_token
  register_value_helper :number_to_currency
  register_value_helper :number_with_delimiter
  register_value_helper :number_to_human_size
  register_value_helper :translate
  register_value_helper :asset_path
  register_value_helper :content_security_policy_nonce
  register_value_helper :l

  register_element :turbo_frame
  register_value_helper :turbo_stream_from

  def can?(query, record) = policy(record).public_send(query)

  def t(key, **)
    key = "#{i18n_scope}#{key}" if key.to_s.start_with?(".")
    translate(key, **)
  end

  def turbo_frame_tag(id, src: nil, **attrs, &)
    attrs[:src] = src if src
    turbo_frame(id: id, **attrs, &)
  end

  def cache_store = Rails.cache

  private

  def vanish(&block)
    return unless block
    capture { block.call(self) }
    nil
  end

  def svg(content)
    raw safe(content.to_s)
  end

  def stat_cell(label, value, color: UI::Theme::INK, icon: nil, tint: nil, delta: nil, sub: nil)
    div(class: "bg-white border border-gray-100 rounded-2xl p-5 flex flex-col justify-between min-h-[118px]") do
      div(class: "flex items-center justify-between gap-2") do
        span(class: "text-[13px] font-medium text-gray-500 truncate") { plain label }

        if delta
          positive = delta.to_f >= 0
          dc = positive ? UI::Theme::GREEN : UI::Theme::RED
          db = positive ? UI::Theme::TINT_GREEN : UI::Theme::TINT_RED
          span(class: "inline-flex items-center text-[11px] font-semibold px-2 py-[2px] rounded-md tabular-nums flex-shrink-0",
               style: "color:#{dc};background:#{db}") do
            plain "#{positive ? '+' : '-'}#{delta.to_f.abs}%"
          end
        end
      end

      div(class: "my-2") do
        render_formatted_metric_value(value)
      end

      if sub
        p(class: "#{UI::Theme::TYPE_CAPTION} truncate") { plain sub }
      end
    end
  end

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

  def meta_cell(label, value = nil, mono: false, &block)
    div(class: "bg-white px-[18px] py-[14px]") do
      p(class: "#{UI::Theme::TYPE_MICRO} mb-1") { plain label }
      if block
        div(class: "mt-0.5") { yield }
      else
        p(class: mono ? UI::Theme::TYPE_MONO : UI::Theme::TYPE_BODY_MD) { plain value.to_s }
      end
    end
  end

  def copyable_mono(value)
    text = value.to_s
    display = text.presence || "—"
    div(class: "flex items-center gap-1.5 group",
        data: { controller: "clipboard", clipboard_text_value: text }) do
      span(class: UI::Theme::TYPE_MONO) { plain display }
      if text.present?
        button(type: "button",
               title: "Copy",
               class: "opacity-0 group-hover:opacity-100 transition-opacity p-0.5 rounded text-gray-400 hover:text-gray-700 focus:opacity-100",
               data: { action: "click->clipboard#copy" }) do
          span(class: "flex w-3 h-3") { render UI::Icon.new(:copy, class: "w-full h-full") }
        end
      end
    end
  end

  def timeline_item(label, timestamp, color, last: false)
    div(class: "flex gap-[14px]") do
      div(class: "flex flex-col items-center flex-shrink-0") do
        div(class: "w-[10px] h-[10px] rounded-full flex-shrink-0 mt-[3px]", style: "background:#{color}")
        div(class: "w-[1px] flex-1 bg-gray-100 mt-1") unless last
      end
      div(class: last ? "" : "pb-4") do
        p(class: UI::Theme::TYPE_BODY_MD) { plain label }
        p(class: UI::Theme::TYPE_CAPTION) { plain fmt_datetime(timestamp) }
      end
    end
  end

  def fmt_datetime(ts) = parse_ts(ts)&.strftime("%d %b %Y, %H:%M") || "—"
  def fmt_datetime_utc(ts) = parse_ts(ts)&.strftime("%d %b %Y at %H:%M UTC") || "—"
  def fmt_date(ts) = parse_ts(ts)&.strftime("%d %b %Y") || "—"

  def parse_ts(ts) = ts.is_a?(String) ? Time.parse(ts) : ts

  def format_money(minor_units, currency: "GHS")
    n = minor_units.to_f / 100
    whole, frac = sprintf("%.2f", n).split(".")
    "#{currency} #{whole.to_i.to_s.reverse.gsub(/(\d{3})(?=\d)/, '\\1,').reverse}.#{frac}"
  end

  def format_money_diff(minor_units, currency: "GHS")
    sign = minor_units.negative? ? "-" : "+"
    "#{sign}#{format_money(minor_units.abs, currency: currency)}"
  end

  def format_ghs(minor_units)
    format_money(minor_units, currency: "GHS")
  end

  def fmt_num(minor_units)
    n = minor_units.to_f / 100
    whole, frac = sprintf("%.2f", n).split(".")
    "#{whole.to_i.to_s.reverse.gsub(/(\d{3})(?=\d)/, '\\1,').reverse}.#{frac}"
  end

  def reserve_detail_row(label, value, stacked: false)
    if stacked
      div(class: "py-2.5") do
        p(class: UI::Theme::TYPE_MICRO) { plain label }
        p(class: "text-[12.5px] text-gray-700 font-medium mt-0.5 leading-relaxed") { plain value.to_s }
      end
    else
      div(class: "py-2.5 flex items-center justify-between") do
        p(class: UI::Theme::TYPE_MICRO) { plain label }
        p(class: "text-[12.5px] text-gray-700 font-medium") { plain value.to_s }
      end
    end
  end

  def i18n_scope
    @i18n_scope ||= self.class.name.delete_suffix("View").underscore.tr("/", ".")
  end
end
