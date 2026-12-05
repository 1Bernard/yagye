# frozen_string_literal: true

module Layout
  # Floating "Setup guide" panel (bottom-right) shown to merchant users in test mode.
  # Rendered by Layout::Shell; visibility toggled by setup_guide_controller.js.
  # State (minimised / dismissed / section open/closed) is kept in localStorage.
  class SetupGuide < ApplicationComponent
    include UI::Theme

    def initialize(progress:)
      @p = progress
    end

    def view_template
      div(
        data: {
          controller:                    "setup-guide",
          "setup_guide_completed_value": @p.all_done?.to_s,
          "setup_guide_kyb_done_value":  @p.kyb_done?.to_s
        },
        style: "position:fixed;bottom:24px;right:24px;z-index:50;width:300px;font-family:inherit"
      ) do
        collapsed_pill
        expanded_panel
      end
    end

    private

    # ── Collapsed pill ─────────────────────────────────────────────────────────

    def collapsed_pill
      button(
        type: "button",
        data: { "setup_guide_target": "pill", action: "click->setup-guide#expand" },
        style: "display:none;align-items:center;gap:8px;padding:10px 16px;" \
               "background:#{CARD_BG};border:1px solid #{BORDER_MED};" \
               "border-radius:999px;box-shadow:0 4px 16px rgba(0,0,0,0.10);" \
               "cursor:pointer;white-space:nowrap"
      ) do
        progress_ring_svg
        span(style: "font-size:13px;font-weight:600;color:#{INK}") { plain "Setup guide" }
        span(style: "font-size:12px;color:#{MUTED_TEXT}") do
          plain "#{@p.completed_count}/#{@p.total_steps}"
        end
      end
    end

    # ── Expanded panel ─────────────────────────────────────────────────────────

    def expanded_panel
      div(
        data: { "setup_guide_target": "panel" },
        style: "background:#{CARD_BG};border:1px solid #{BORDER_MED};" \
               "border-radius:16px;box-shadow:0 8px 32px rgba(0,0,0,0.12);overflow:hidden"
      ) do
        panel_header
        div(data: { "setup_guide_target": "body" }) do
          progress_bar
          section_integration
          section_test
          section_live
          completion_footer if @p.all_done?
        end
      end
    end

    # ── Header ─────────────────────────────────────────────────────────────────

    def panel_header
      div(style: "display:flex;align-items:center;justify-content:space-between;" \
                 "padding:14px 16px 12px;border-bottom:1px solid #{BORDER}") do
        span(style: "font-size:14px;font-weight:700;color:#{INK}") { plain "Setup guide" }
        div(style: "display:flex;align-items:center;gap:2px") do
          header_icon_btn("Minimise", "setup-guide#minimize") do
            span(class: "flex", style: "width:14px;height:14px;color:#{MUTED_TEXT}") do
              render UI::Icon.new(:minus, class: "w-full h-full")
            end
          end
          header_icon_btn("Dismiss", "setup-guide#dismiss") do
            span(class: "flex", style: "width:14px;height:14px;color:#{MUTED_TEXT}") do
              render UI::Icon.new(:x, class: "w-full h-full")
            end
          end
        end
      end
    end

    def header_icon_btn(title, action, &)
      button(
        type: "button", title: title,
        data: { action: "click->#{action}" },
        style: "padding:4px;border:none;background:transparent;cursor:pointer;" \
               "border-radius:6px;line-height:0;display:flex;align-items:center",
        &
      )
    end

    # ── Progress bar ───────────────────────────────────────────────────────────

    def progress_bar
      pct = (@p.completed_count.to_f / @p.total_steps * 100).round
      div(style: "padding:10px 16px 0") do
        div(style: "height:4px;background:#{BORDER};border-radius:999px;overflow:hidden") do
          div(style: "height:100%;width:#{pct}%;background:#{BRAND};" \
                     "border-radius:999px;transition:width 400ms ease")
        end
        div(style: "margin-top:6px;font-size:11px;color:#{MUTED_TEXT}") do
          plain "#{@p.completed_count} of #{@p.total_steps} steps completed"
        end
      end
    end

    # ── Sections ───────────────────────────────────────────────────────────────

    def section_integration
      guide_section("integration", "Set up your integration", @p.integration_complete?) do
        step_row "Create a test API key",        done: @p.api_key_done?,       href: developers_path
        step_row "Add a webhook endpoint",        done: @p.webhook_done?,       href: developers_path(tab: "webhooks")
      end
    end

    def section_test
      guide_section("test", "See your first payment", @p.test_complete?) do
        step_row "Make a test payment",      done: @p.test_payment_done?,    href: developers_path,
                 hint: "Use your test API key to create a checkout session, then pay with a Simulator MSISDN"
        step_row "Confirm webhook delivery", done: @p.webhook_delivery_done?, href: developers_path(tab: "logs")
      end
    end

    def section_live
      locked = !@p.kyb_done?
      div(style: "border-top:1px solid #{BORDER}") do
        div(style: "display:flex;align-items:center;justify-content:space-between;" \
                   "padding:12px 16px;#{locked ? '' : 'cursor:pointer'}") do
          span(style: "font-size:13px;font-weight:600;color:#{locked ? MUTED_TEXT : INK}") do
            plain "Go live"
          end
          span(class: "flex", style: "width:14px;height:14px;color:#{MUTED_TEXT}") do
            render UI::Icon.new(locked ? :lock : :check_circle, class: "w-full h-full")
          end
        end
      end
    end

    def guide_section(key, label, complete, &body)
      div(style: "border-top:1px solid #{BORDER}") do
        button(
          type: "button",
          data: { action: "click->setup-guide#toggleSection", "section_key": key },
          style: "display:flex;align-items:center;justify-content:space-between;" \
                 "width:100%;padding:12px 16px;border:none;background:transparent;" \
                 "cursor:pointer;text-align:left"
        ) do
          span(style: "font-size:13px;font-weight:600;color:#{INK}") { plain label }
          span(
            class: "flex",
            data: { "setup_guide_target": "chevron#{key.capitalize}" },
            style: "width:14px;height:14px;color:#{MUTED_TEXT};transition:transform 200ms;flex-shrink:0"
          ) { render UI::Icon.new(:chev, class: "w-full h-full") }
        end
        section_key = "section#{key.capitalize}"
        div(data: { "setup_guide_target": section_key }, style: "padding:0 16px 12px", &body)
      end
    end

    def step_row(label, done:, href:, hint: nil)
      a(
        href: href,
        style: "display:flex;align-items:flex-start;gap:10px;padding:5px 0;text-decoration:none"
      ) do
        span(class: "flex flex-shrink-0", style: "width:18px;height:18px;margin-top:1px") do
          if done
            span(style: "color:#{GREEN};display:flex;width:100%;height:100%") do
              render UI::Icon.new(:check_circle, class: "w-full h-full")
            end
          else
            span(style: "display:block;width:18px;height:18px;border-radius:50%;" \
                        "border:2px solid #{BORDER_MED};flex-shrink:0")
          end
        end
        div do
          div(style: "font-size:13px;color:#{done ? MUTED_TEXT : INK};" \
                     "#{'text-decoration:line-through;' if done}") { plain label }
          if hint && !done
            div(style: "font-size:11px;color:#{SUBTLE_TEXT};margin-top:1px") { plain hint }
          end
        end
      end
    end

    def completion_footer
      div(style: "border-top:1px solid #{BORDER};padding:12px 16px") do
        button(
          type: "button",
          data: { action: "click->setup-guide#permanentlyDismiss" },
          style: "width:100%;padding:8px 12px;border-radius:9px;border:1px solid #{BORDER_MED};" \
                 "background:#{SURFACE};font-size:12.5px;font-weight:600;color:#{MUTED_TEXT};" \
                 "cursor:pointer;transition:background 140ms"
        ) { plain "Got it, dismiss" }
      end
    end

    def progress_ring_svg
      r    = 8
      circ = (2 * Math::PI * r).round(2)
      pct  = @p.completed_count.to_f / @p.total_steps
      dash = (pct * circ).round(2)
      raw safe(
        %(<svg viewBox="0 0 20 20" style="width:20px;height:20px;transform:rotate(-90deg);flex-shrink:0">
          <circle cx="10" cy="10" r="#{r}" fill="none" stroke="#{BORDER_MED}" stroke-width="2"/>
          <circle cx="10" cy="10" r="#{r}" fill="none" stroke="#{BRAND}" stroke-width="2"
                  stroke-dasharray="#{dash} #{circ}" stroke-linecap="round"/>
        </svg>)
      )
    end
  end
end
