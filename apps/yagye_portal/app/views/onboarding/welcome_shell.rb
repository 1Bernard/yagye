# frozen_string_literal: true

require "base64"

module Onboarding
  # Split-canvas onboarding shell shared by Merchant (/welcome) and Internal Staff
  # welcome experiences. Pairs a calm, theme-aware left workspace (UI::Theme tokens)
  # with Auth::Shell's signature #3D47F5 right showcase stage and dynamic, realistic
  # Portal UI cards.
  class WelcomeShell < ApplicationComponent
    include UI::Theme

    def initialize(overline:, title:, subtitle:, showcase:)
      @overline = overline
      @title    = title
      @subtitle = subtitle
      @showcase = showcase
    end

    def view_template
      content_for(:body_class) { "h-screen overflow-hidden" }
      welcome_styles

      div(class: "fixed inset-0 flex", style: "background:#{CARD_BG};color:#{INK}") do
        left_workspace { yield }
        right_showcase
      end

      render UI::Flash.new(flash: flash)
    end

    private

    def welcome_styles
      style do
        raw safe(<<~CSS)
          html, body { margin: 0; padding: 0; }

          @keyframes wyQuietReveal {
            from { opacity: 0; transform: translateY(8px); }
            to   { opacity: 1; transform: translateY(0); }
          }
          @keyframes wyDashCardReveal {
            from { opacity: 0; transform: translateY(10px); }
            to   { opacity: 1; transform: translateY(0); }
          }
          @keyframes wyOverlayCardReveal {
            from { opacity: 0; transform: translate(0, calc(-50% + 12px)); }
            to   { opacity: 1; transform: translate(0, -50%); }
          }

          .wy-reveal-1 { animation: wyQuietReveal 400ms cubic-bezier(0.22, 1, 0.36, 1) 0ms both; }
          .wy-reveal-2 { animation: wyQuietReveal 400ms cubic-bezier(0.22, 1, 0.36, 1) 65ms both; }
          .wy-reveal-3 { animation: wyQuietReveal 400ms cubic-bezier(0.22, 1, 0.36, 1) 130ms both; }
          .wy-reveal-4 { animation: wyQuietReveal 400ms cubic-bezier(0.22, 1, 0.36, 1) 195ms both; }

          .wy-anim-dash    { animation: wyDashCardReveal 500ms cubic-bezier(0.22, 1, 0.36, 1) 90ms both; }
          .wy-anim-overlay { animation: wyOverlayCardReveal 540ms cubic-bezier(0.22, 1, 0.36, 1) 210ms both; }

          body[data-theme="dark"] .wy-brand-wordmark {
            filter: brightness(0) invert(1);
          }
          @media (prefers-color-scheme: dark) {
            body:not([data-theme="light"]) .wy-brand-wordmark {
              filter: brightness(0) invert(1);
            }
          }

          .wy-quiet-btn {
            background: none;
            border: none;
            padding: 0;
            font-size: 11.5px;
            font-weight: 500;
            color: #{MUTED_TEXT};
            cursor: pointer;
            font-family: inherit;
            transition: color 120ms ease;
          }
          .wy-quiet-btn:hover { color: #{INK}; }
          .wy-quiet-btn.is-copied { color: #{GREEN}; font-weight: 600; }

          .wy-inline-action {
            background: none;
            border: none;
            padding: 2px 4px;
            font-size: 12px;
            font-weight: 500;
            color: #{MUTED_TEXT};
            cursor: pointer;
            display: inline-flex;
            align-items: center;
            gap: 4px;
            font-family: inherit;
            transition: color 120ms ease;
          }
          .wy-inline-action:hover { color: #{INK}; }
          .wy-inline-action.is-copied { color: #{GREEN}; font-weight: 600; }

          .wy-recovery-cell {
            background: #{SURFACE};
            border: 1px solid #{BORDER_MED};
            border-radius: 7px;
            padding: 6.5px 5px;
            text-align: center;
            font-size: 11px;
            font-weight: 600;
            letter-spacing: 0.03em;
            color: #{INK};
            cursor: pointer;
            transition: border-color 120ms ease, background 120ms ease, color 120ms ease;
          }
          .wy-recovery-cell:hover {
            border-color: #{BRAND};
            color: #{BRAND};
          }
          .wy-recovery-cell.is-copied {
            border-color: #{GREEN};
            color: #{GREEN};
          }

          .wy-step-row {
            display: flex;
            align-items: baseline;
            gap: 11px;
            padding: 10px 2px;
            border-bottom: 1px solid #{BORDER};
            text-decoration: none;
            color: inherit;
          }
          .wy-step-row:hover .wy-step-title { color: #{BRAND}; }
          .wy-step-row:hover .wy-step-arrow { transform: translateX(2px); color: #{BRAND}; }
          .wy-step-title {
            font-size: 13px;
            font-weight: 600;
            color: #{INK};
            transition: color 120ms ease;
          }
          .wy-step-arrow {
            font-size: 13px;
            color: #{SUBTLE_TEXT};
            transition: transform 140ms ease, color 140ms ease;
            flex-shrink: 0;
          }
        CSS
      end
    end

    # ── Left Workspace (Theme-aware UI::Theme tokens) ─────────────────────────

    def left_workspace(&content)
      main(class: "flex-1 flex flex-col justify-between px-6 py-8 lg:px-14 lg:py-9 overflow-y-auto") do
        div(class: "shrink-0") do
          img(src: asset_path("yagye-text.png"), alt: "Yagye", class: "wy-brand-wordmark h-8 w-auto block")
        end

        div(class: "w-full max-w-[472px] my-auto mx-auto py-4") do
          div(class: "wy-reveal-1") do
            p(class: "mb-3 text-[10px] font-bold uppercase tracking-[0.22em]",
              style: "color:#{BRAND};font-family:'Plus Jakarta Sans',sans-serif") do
              plain @overline
            end

            h1(class: "text-[32px] font-extrabold leading-[1.1] tracking-[-0.03em] mb-2.5",
               style: "color:#{INK};font-family:'Plus Jakarta Sans',sans-serif;text-wrap:balance") do
              plain @title
            end

            p(class: "text-[13.5px] leading-[1.55] mb-6", style: "color:#{MUTED_TEXT}") do
              plain @subtitle
            end
          end

          content.call
        end

        p(class: "shrink-0 text-[11px] text-center w-full m-0", style: "color:#{SUBTLE_TEXT}") do
          plain "© #{Time.current.year} Yagye Technologies. All rights reserved."
        end
      end
    end

    # ── Right Showcase Stage (#3D47F5 + Realistic Product UI Cards) ───────────

    def right_showcase
      aside(class: "hidden lg:block w-[52%] shrink-0 p-7 h-full", aria: { hidden: "true" }) do
        div(class: "h-full flex flex-col rounded-[20px] overflow-hidden",
            style: "background-color:#{BRAND}") do
          showcase_header
          showcase_cards_stage
          showcase_networks_footer
        end
      end
    end

    def showcase_header
      div(class: "shrink-0 px-8 pt-8 pb-5") do
        p(class: "text-[9px] font-bold uppercase tracking-[0.16em] mb-2",
          style: "color:rgba(255,255,255,0.55)") do
          plain @showcase[:overline]
        end

        h2(class: "text-[24px] font-extrabold text-white leading-[1.15] tracking-[-0.02em] mb-2",
           style: "font-family:'Plus Jakarta Sans',sans-serif") do
          Array(@showcase[:headline_lines]).each_with_index do |line, idx|
            br if idx.positive?
            plain line
          end
        end

        p(class: "text-[12px] leading-[1.5] m-0",
          style: "color:rgba(255,255,255,0.82)") do
          plain @showcase[:subcopy]
        end
      end
    end

    def showcase_cards_stage
      # Explicit light-surface reset inside the realistic white SaaS product cards
      # so they retain crisp white card realism regardless of outer data-theme.
      div(class: "flex-1 relative overflow-hidden", style: "color:#111827") do
        div(class: "wy-anim-dash absolute",
            style: "top:5%;left:32px;width:59%") do
          div(style: "background:#ffffff;border-radius:14px;overflow:hidden;display:flex;flex-direction:column;" \
                     "box-shadow:0 20px 25px -5px rgba(0,0,0,0.14),0 8px 10px -6px rgba(0,0,0,0.1)") do
            render_dashboard_topbar
            render_dashboard_stats
            render_dashboard_table
          end
        end

        div(class: "wy-anim-overlay absolute z-10",
            style: "top:51%;transform:translateY(-50%);right:26px;width:46.5%") do
          div(style: "background:#ffffff;border-radius:14px;overflow:hidden;" \
                     "box-shadow:0 25px 50px -12px rgba(10,14,52,0.34)") do
            render_overlay_card(@showcase[:overlay])
          end
        end
      end
    end

    def render_dashboard_topbar
      div(style: "display:flex;align-items:center;gap:8px;padding:13px 18px;border-bottom:1px solid #f3f4f6") do
        span(style: "display:inline-flex;align-items:center;font-size:11px;color:#6b7280;font-weight:500;" \
                    "border:1px solid #e5e7eb;border-radius:8px;padding:5px 11px;background:#ffffff;white-space:nowrap") do
          plain @showcase[:topbar_chip]
        end

        div(style: "margin-left:auto;display:flex;align-items:center;gap:9px") do
          div(class: "flex -space-x-1.5") do
            Auth::Shell::AVATAR_SVGS.first(@showcase[:avatar_count] || 3).each do |svg|
              img(src: "data:image/svg+xml;base64,#{Base64.strict_encode64(svg)}",
                  alt: "",
                  class: "w-6 h-6 rounded-full ring-2 ring-white object-cover")
            end
          end

          span(style: "font-size:10px;font-weight:600;color:#ffffff;background:#{BRAND};" \
                      "border-radius:8px;padding:6px 11px;white-space:nowrap") do
            plain @showcase[:topbar_cta]
          end
        end
      end
    end

    def render_dashboard_stats
      div(style: "display:grid;grid-template-columns:1fr 1fr;border-bottom:1px solid #f3f4f6") do
        Array(@showcase[:stats]).each_with_index do |tile, idx|
          border_left = idx.positive? ? "border-left:1px solid #f3f4f6;" : ""
          div(style: "position:relative;padding:12px 15px;overflow:hidden;#{border_left}") do
            p(style: "font-size:10px;color:#9ca3af;font-weight:500;margin:0 0 4px") { plain tile[:label] }
            p(class: "tabular-nums",
              style: "font-size:21px;font-weight:700;color:#111827;line-height:1;margin:0 0 8px") do
              plain tile[:value]
            end
            div(style: "display:flex;align-items:center;gap:5px") do
              span(style: "display:inline-flex;align-items:center;justify-content:center;width:15px;height:15px;" \
                          "border-radius:50%;background:#22c55e;color:#ffffff;font-size:8px;font-weight:700") do
                plain "↑"
              end
              span(style: "font-size:10px;font-weight:600;color:#16a34a") { plain tile[:delta] }
            end
            div(style: "position:absolute;right:12px;top:13px;width:74px;height:44px") do
              raw safe(sparkline_svg(tile[:pts], tile[:color], tile[:id]))
            end
          end
        end
      end
    end

    def render_dashboard_table
      div(style: "display:flex;flex-direction:column") do
        div(style: "padding:11px 18px 7px;font-size:11px;font-weight:700;color:#1f2937;letter-spacing:-0.01em") do
          plain @showcase[:table_title]
        end

        grid_tpl = "grid-template-columns:1.85fr 1fr 0.9fr 1.45fr;column-gap:8px"

        div(style: "display:grid;#{grid_tpl};align-items:center;padding:0 18px 7px;border-bottom:1px solid #f3f4f6") do
          Array(@showcase[:table_headers]).each do |header|
            span(class: "truncate",
                 style: "font-size:9px;color:#9ca3af;font-weight:600;text-transform:uppercase;letter-spacing:0.04em") do
              plain header
            end
          end
        end

        Array(@showcase[:table_rows]).each_with_index do |row, idx|
          row_bg = idx.odd? ? "#fafafa" : "#ffffff"
          badge_style = case row[:tone]
          when :high then "background:#fee2e2;color:#dc2626"
          when :med  then "background:#fef9c3;color:#ca8a04"
          else            "background:#dcfce7;color:#16a34a"
          end

          div(style: "display:grid;#{grid_tpl};align-items:center;padding:0 18px;" \
                     "border-bottom:1px solid #f9fafb;background:#{row_bg}") do
            div(style: "display:flex;align-items:center;gap:9px;padding:7.5px 0;min-width:0") do
              div(style: "width:25px;height:25px;border-radius:50%;display:flex;align-items:center;" \
                         "justify-content:center;font-size:9px;font-weight:700;color:#ffffff;flex-shrink:0;" \
                         "background:#{row[:color]}") do
                plain row[:init]
              end
              span(class: "truncate", style: "font-size:11px;font-weight:600;color:#374151") { plain row[:name] }
            end

            div(style: "display:flex;align-items:center") do
              span(style: "display:inline-flex;align-items:center;gap:4px;font-size:8.5px;font-weight:700;" \
                          "padding:2px 6.5px;border-radius:4px;#{badge_style}") do
                span(style: "display:inline-block;width:5px;height:5px;border-radius:1.5px;background:currentColor;opacity:0.72")
                plain row[:badge]
              end
            end

            span(class: "tabular-nums", style: "font-size:11px;font-weight:500;color:#4b5563") { plain row[:rate] }

            div(style: "display:flex;align-items:center;gap:7px;padding-right:2px") do
              div(style: "flex:1;height:7px;border-radius:999px;background:#e5e7eb;overflow:hidden") do
                div(style: "height:100%;border-radius:999px;width:#{row[:bar]}%;background:#{BRAND}")
              end
              span(class: "tabular-nums",
                   style: "font-size:10px;color:#6b7280;font-weight:500;width:44px;text-align:right;flex-shrink:0") do
                plain row[:amount]
              end
            end
          end
        end
      end
    end

    def render_overlay_card(ov)
      return unless ov

      # Header
      div(style: "display:flex;align-items:center;justify-content:space-between;padding:13px 16px;border-bottom:1px solid #f3f4f6") do
        span(style: "font-size:12px;font-weight:700;color:#111827;letter-spacing:-0.01em") { plain ov[:title] }
        span(style: "font-size:17px;color:#d1d5db;line-height:1") { plain "×" }
      end

      # Input / Filter Bar
      div(style: "padding:11px 16px 13px;border-bottom:1px solid #f3f4F6") do
        p(style: "font-size:10px;font-weight:600;color:#6b7280;margin:0 0 7px") { plain ov[:bar_label] }
        div(style: "display:flex;align-items:center;gap:6px") do
          div(class: ov[:bar_input_mono] ? "font-mono" : nil,
              style: "flex:1;display:flex;align-items:center;justify-content:space-between;" \
                     "border:1px solid #e5e7eb;border-radius:8px;padding:7px 10px;background:#ffffff;" \
                     "min-width:0;font-size:10px;color:#4b5563") do
            span(class: "truncate") { plain ov[:bar_input] }
            if ov[:bar_dot_color].present?
              span(style: "color:#{ov[:bar_dot_color]};margin-left:4px;flex-shrink:0") { plain "●" }
            else
              span(style: "color:#9ca3af;margin-left:4px;flex-shrink:0") { plain "⊕" }
            end
          end

          if (badge = ov[:bar_badge])
            badge_css = if badge[:tone] == :green
                          "color:#15803d;background:#dcfce7;border:1px solid #bbf7d0;padding:6.5px 8.5px"
            else
                          "color:#ffffff;background:#{BRAND};padding:7.5px 9.5px"
            end
            span(style: "flex-shrink:0;font-size:10px;font-weight:600;border-radius:8px;white-space:nowrap;#{badge_css}") do
              plain badge[:text]
            end
          end

          span(style: "flex-shrink:0;font-size:10px;font-weight:600;color:#ffffff;background:#{BRAND};" \
                      "border-radius:8px;padding:7.5px 9.5px;white-space:nowrap") do
            plain ov[:bar_cta]
          end
        end
      end

      # Items List
      div(style: "padding:11px 16px 6px;border-bottom:1px solid #f3f4f6") do
        p(style: "font-size:10px;font-weight:600;color:#6b7280;margin:0 0 10px") { plain ov[:list_label] }

        Array(ov[:items]).each do |item|
          div(style: "display:flex;align-items:center;gap:10px;margin-bottom:11px") do
            span(style: "width:31px;height:31px;border-radius:50%;display:flex;align-items:center;" \
                        "justify-content:center;font-size:10.5px;font-weight:700;color:#ffffff;" \
                        "flex-shrink:0;background:#{item[:avatar_bg]}") do
              plain item[:avatar]
            end

            div(style: "flex:1;min-width:0") do
              div(style: "display:flex;align-items:center;gap:6px;margin-bottom:1.5px") do
                span(class: [ "truncate", (item[:name_mono] ? "font-mono" : nil) ].compact.join(" "),
                     style: "font-size:11px;font-weight:600;color:#1f2937") do
                  plain item[:name]
                end
                if item[:tag].present?
                  span(style: "font-size:8px;font-weight:700;color:#1d4ed8;background:#eff6ff;" \
                              "border:1px solid #dbeafe;padding:1px 4.5px;border-radius:4px;flex-shrink:0") do
                    plain item[:tag]
                  end
                end
              end
              span(class: "truncate block", style: "font-size:10px;color:#9ca3af") { plain item[:sub] }
            end

            right_style = item[:right_bold] ? "color:#111827;font-weight:600" : "color:#6b7280;font-weight:500"
            span(class: "tabular-nums", style: "flex-shrink:0;font-size:10px;#{right_style}") do
              plain item[:right]
            end
          end
        end
      end

      # Footer Bar
      div(style: "padding:12px 16px 14px") do
        p(style: "font-size:10px;font-weight:600;color:#6b7280;margin:0 0 7px") { plain ov[:footer_label] }
        div(style: "display:flex;align-items:center;gap:6px") do
          div(class: "font-mono truncate",
              style: "flex:1;border:1px solid #e5e7eb;border-radius:8px;padding:7px 10px;" \
                     "background:#f9fafb;min-width:0;font-size:10px;color:#6b7280") do
            plain ov[:footer_value]
          end
          span(style: "flex-shrink:0;font-size:10px;font-weight:600;color:#ffffff;background:#{BRAND};" \
                      "border-radius:8px;padding:7.5px 9.5px;white-space:nowrap") do
            plain ov[:footer_cta]
          end
        end
      end
    end

    def showcase_networks_footer
      div(class: "shrink-0 px-8 pt-4 pb-6",
          style: "border-top:1px solid rgba(255,255,255,0.1)") do
        p(class: "text-[9px] font-bold uppercase tracking-[0.18em] mb-2.5 m-0",
          style: "color:rgba(255,255,255,0.45)") do
          plain "Supported Networks"
        end
        div(class: "flex items-center gap-4") do
          Auth::Shell::NETWORK_LOGOS.each_value do |svg|
            img(src: "data:image/svg+xml;base64,#{Base64.strict_encode64(svg.strip)}",
                alt: "",
                class: "h-[18px] w-auto object-contain",
                style: "opacity:0.78")
          end
        end
      end
    end

    def sparkline_svg(pts, color, grad_id)
      lo   = pts.min.to_f
      hi   = pts.max.to_f
      rng  = (hi - lo).nonzero? || 1.0
      w    = 72
      h    = 44
      step = w.to_f / (pts.length - 1)

      coords = pts.each_with_index.map do |v, i|
        x = (i * step).round(2)
        y = (h - ((v - lo) / rng * h * 0.78) - h * 0.11).round(2)
        [ x, y ]
      end

      d = coords.each_with_index.map do |(x, y), i|
        if i.zero?
          "M#{x},#{y}"
        else
          px, py = coords[i - 1]
          mx = ((x + px) / 2).round(2)
          "C#{mx},#{py} #{mx},#{y} #{x},#{y}"
        end
      end.join(" ")

      area = "#{d} L#{coords.last[0]},#{h} L0,#{h} Z"

      <<~SVG
        <svg viewBox="0 0 #{w} #{h}" fill="none" xmlns="http://www.w3.org/2000/svg" style="width:74px;height:44px;overflow:visible">
          <defs>
            <linearGradient id="#{grad_id}" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stop-color="#{color}" stop-opacity="0.25"/>
              <stop offset="100%" stop-color="#{color}" stop-opacity="0"/>
            </linearGradient>
          </defs>
          <path d="#{area}" fill="url(##{grad_id})" />
          <path d="#{d}" stroke="#{color}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>
          <circle cx="#{coords.last[0]}" cy="#{coords.last[1]}" r="3" fill="#{color}"/>
        </svg>
      SVG
    end
  end
end
