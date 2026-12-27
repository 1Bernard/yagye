# frozen_string_literal: true

module Notifications
  class RowComponent < ApplicationComponent
    # Urgency overrides event-type coloring for critical/warning alerts.
    URGENCY_ICON = {
      "critical" => { icon: :alert_triangle, bg: "#fee2e2", fg: UI::Theme::RED },
      "warning"  => { icon: :alert_triangle, bg: "#fef3c7", fg: UI::Theme::AMBER }
    }.freeze

    # Exact event_type matches take precedence over category fallbacks below.
    EVENT_ICON_EXACT = {
      "payment.succeeded" => { icon: :arrow_down_circle, bg: "#dcfce7", fg: UI::Theme::GREEN },
      "payment.received"  => { icon: :arrow_down_circle, bg: "#dcfce7", fg: UI::Theme::GREEN },
      "payment.failed"    => { icon: :x_circle,          bg: "#fee2e2", fg: UI::Theme::RED },
      "payment.refunded"  => { icon: :refresh,           bg: "#dbeafe", fg: "#2563eb" }
    }.freeze

    # Category fallback — matched on the first segment of event_type.
    EVENT_ICON = {
      "payment"  => { icon: :arrow_down_circle, bg: "#dcfce7", fg: UI::Theme::GREEN },
      "refund"   => { icon: :refresh,           bg: "#dbeafe", fg: "#2563eb" },
      "dispute"  => { icon: :flag,              bg: "#fef3c7", fg: UI::Theme::AMBER },
      "payout"   => { icon: :paper_plane,       bg: "#ede9fe", fg: "#7c3aed" },
      "api_key"  => { icon: :hash,              bg: "#f1f5f9", fg: "#475569" },
      "kyb"      => { icon: :shield,            bg: "#dbeafe", fg: "#2563eb" },
      "team"     => { icon: :users,             bg: "#f0fdf4", fg: "#15803d" },
      "reserve"  => { icon: :lock,              bg: "#faf5ff", fg: "#7c3aed" }
    }.freeze

    DEFAULT_ICON = { icon: :bell, bg: "#f1f5f9", fg: "#64748b" }.freeze

    def initialize(notification:)
      @notification = notification
    end

    def view_template
      n       = @notification
      unread  = !n.read?
      palette = resolve_palette(n)

      div(id: "notif-#{n.id}",
          style: "border-bottom:1px solid var(--border);") do
        a(href: notification_open_path(n),
          data: n.event_type&.include?("export") ? { turbo: "false" } : {},
          style: "display:flex;gap:12px;padding:12px 16px;text-decoration:none;" \
                 "background:#{unread ? 'var(--notif-unread-bg,#f8faff)' : 'var(--card-bg)'};" \
                 "transition:background 120ms;") do
          # Icon circle
          span(style: "display:flex;align-items:center;justify-content:center;flex-shrink:0;" \
                      "width:32px;height:32px;border-radius:9px;" \
                      "background:#{palette[:bg]};margin-top:1px;") do
            span(style: "display:flex;width:14px;height:14px;color:#{palette[:fg]};") do
              render UI::Icon.new(palette[:icon], class: "w-full h-full")
            end
          end

          # Content
          div(style: "flex:1;min-width:0;") do
            # Title row + timestamp
            div(style: "display:flex;align-items:baseline;justify-content:space-between;gap:8px;") do
              p(style: "font-size:12.5px;font-weight:#{unread ? '700' : '600'};" \
                       "color:var(--ink);margin:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;flex:1;min-width:0;") do
                plain n.title
              end
              span(style: "font-size:10.5px;color:var(--subtle-text);white-space:nowrap;flex-shrink:0;",
                   title: n.created_at.strftime("%d %b %Y, %H:%M")) do
                plain relative_time(n.created_at)
              end
            end

            # Body
            p(style: "font-size:11.5px;color:var(--muted-text);margin:2px 0 0;line-height:1.45;" \
                     "overflow:hidden;text-overflow:ellipsis;white-space:nowrap;") do
              plain format_body(n.body)
            end
          end

          # Unread dot on far right
          if unread
            span(style: "display:flex;align-items:center;flex-shrink:0;padding-top:6px;") do
              span(style: "width:6px;height:6px;border-radius:50%;background:var(--brand,#3b82f6);")
            end
          end
        end
      end
    end

    private

    def resolve_palette(n)
      URGENCY_ICON[n.urgency] ||
        EVENT_ICON_EXACT[n.event_type.to_s] ||
        EVENT_ICON[n.event_type.to_s.split(".").first] ||
        DEFAULT_ICON
    end

    def relative_time(time)
      diff = Time.current - time
      if diff < 60
        "just now"
      elsif diff < 3600
        "#{(diff / 60).round}m ago"
      elsif diff < 86400
        "#{(diff / 3600).round}h ago"
      elsif time.to_date == Date.yesterday
        "Yesterday"
      elsif diff < 604_800
        time.strftime("%A")
      elsif time.year == Date.current.year
        time.strftime("%-d %b")
      else
        time.strftime("%-d %b %Y")
      end
    end

    # Truncate long ref IDs at the end of body strings so they don't overflow.
    def format_body(body)
      body.to_s.gsub(/([a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12})/i) do |uuid|
        uuid.first(8) + "…"
      end.truncate(90)
    end
  end
end
