# frozen_string_literal: true

module Developers
  class ProvidersIndexView < ApplicationComponent
    include UI::Theme

    METHOD_LABELS = {
      "mobile_money" => "MoMo",
      "card"         => "Card",
      "bank_transfer" => "Bank"
    }.freeze

    def initialize(connections:, psps:, kyb_locked: false, kyb_submitted: false, live_locked: false)
      @connections   = connections
      @psps          = psps
      @kyb_locked    = kyb_locked
      @kyb_submitted = kyb_submitted
      @live_locked   = live_locked
    end

    def view_template
      render Layout::Shell.new(
        active_nav:  :psp_providers,
        title:       "PSP Providers",
        breadcrumbs: [ { label: "PSP Providers" } ]
      ) do
        render UI::PageHeader.new(
          title:    "PSP Providers",
          subtitle: "Connect external payment providers for intelligent routing and failover."
        ) do
          unless @kyb_locked || @live_locked
            render UI::Button.new(variant: :primary,
                                  href: new_developers_provider_path,
                                  data: { turbo_frame: "drawer-frame" }) do
              render UI::Icon.new(:plus, class: ICON_SM)
              plain "Add PSP"
            end
          end
        end

        if @kyb_locked
          render Shared::KybFeatureGate.new(feature: :psp_providers, kyb_submitted: @kyb_submitted)
        elsif @live_locked
          render Shared::LiveModeGate.new(feature: :psp_providers)
        else
          stat_band
          connections_table
          routing_context_note unless @connections.empty?
        end
      end
    end

    private

    def stat_band
      total    = @connections.size
      active   = @connections.count { |c| c["status"] == "active" }
      modes    = @connections.map { |c| c["mode"] }.compact.uniq.size
      live_cnt = @connections.count { |c| c["mode"] == "live" && c["status"] == "active" }

      render UI::Grid.new(columns: 4) do
        stat_cell("Connected",   total.to_s,    sub: "Configured PSP credentials")
        stat_cell("Active",      active.to_s,   sub: "Enabled for transaction routing")
        stat_cell("Modes",       modes.to_s,    sub: "Environments configured")
        stat_cell("Live active", live_cnt.to_s, sub: "Production rails ready")
      end
    end

    def connections_table
      if @connections.empty?
        empty_state
        return
      end

      div(class: "#{TABLE_CARD} mt-2") do
        div(class: "overflow-x-auto") do
          table(class: "w-full") do
            thead do
              tr(class: TABLE_HEADER) do
                th(class: TABLE_TH) { plain "Priority" }
                th(class: TABLE_TH) { plain "Provider" }
                th(class: TABLE_TH) { plain "Mode" }
                th(class: TABLE_TH) { plain "Methods" }
                th(class: TABLE_TH) { plain "Status" }
                th(class: TABLE_TH)
              end
            end
            tbody do
              @connections.sort_by { |c| [ c["priority"].to_i, c["provider_code"].to_s ] }
                          .each { |c| connection_row(c) }
            end
          end
        end
      end
    end

    def connection_row(conn)
      status   = conn["status"] || "active"
      psp_info = @psps.find { |p| p[:code] == conn["provider_code"] } || {}
      label    = psp_info[:label] || conn["provider_name"] || conn["provider_code"].to_s.titleize
      methods  = Array(conn["enabled_methods"])
      priority  = conn["priority"].to_i
      disabled  = status == "disabled"

      tr(class: "#{TABLE_ROW} group #{disabled ? 'opacity-60' : ''}") do
        # Priority — routing order: 1 = highest
        td(class: "#{TABLE_CELL} w-24") do
          div(class: "inline-flex items-center gap-1.5") do
            span(class: "w-5 h-5 rounded-full bg-gray-100 flex items-center justify-center text-[11px] font-bold text-gray-500") do
              plain priority.to_s
            end
            span(class: TYPE_CAPTION) { plain priority == 1 ? "Primary" : "Fallback" }
          end
        end

        # Provider name + code
        td(class: TABLE_CELL) do
          p(class: TYPE_BODY_MD) { plain label }
          p(class: TYPE_CAPTION) { plain conn["provider_code"].to_s }
        end

        # Mode
        td(class: TABLE_CELL) do
          css = conn["mode"] == "live" ? "#{BADGE_XS} #{STATUS_SUCCESS}" : "#{BADGE_XS} #{STATUS_NEUTRAL}"
          span(class: css) { plain (conn["mode"] || "").capitalize }
        end

        # Methods
        td(class: TABLE_CELL) do
          div(class: "flex items-center gap-1 flex-wrap") do
            if methods.any?
              methods.each do |m|
                span(class: "#{BADGE_XS} #{STATUS_NEUTRAL}") do
                  plain METHOD_LABELS.fetch(m, m.to_s.humanize)
                end
              end
            else
              span(class: TYPE_CAPTION) { plain "—" }
            end
          end
        end

        # Status
        td(class: TABLE_CELL) do
          render UI::StatusBadge.new(status)
        end

        # Actions
        td(class: "#{TABLE_CELL} text-right pr-5") do
          div(class: "relative inline-block", data_controller: "dropdown") do
            button(type: "button", class: ROWBTN,
                   data: { action: "click->dropdown#toggle" }) do
              render UI::Icon.new(:dots_vertical, class: ICON_SM)
            end

            div(class: "#{DROPDOWN_MENU} top-full mt-1 right-0 min-w-[160px]",
                data_dropdown_target: "menu") do
              a(href: edit_developers_provider_path(conn["id"]),
                class: DROPDOWN_ITEM,
                data: { turbo_frame: "drawer-frame" }) do
                render UI::Icon.new(:edit, class: ICON_SM)
                plain "Edit"
              end

              unless disabled
                div(class: DROPDOWN_SEP)
                form(action: deactivate_developers_provider_path(conn["id"]), method: "post",
                     data: { turbo_confirm: "Disable #{label}? Payments will stop routing through it." }) do
                  input(type: "hidden", name: "_method",            value: "post")
                  input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
                  button(type: "submit", class: DROPDOWN_ITEM_DANGER) { plain "Disable" }
                end
              end
            end
          end
        end
      end
    end

    def routing_context_note
      div(class: "mt-3 bg-white border border-gray-100 rounded-2xl px-6 py-4 flex items-start gap-3") do
        span(class: "flex w-[14px] h-[14px] flex-shrink-0 text-gray-400 mt-[1px]") do
          render UI::Icon.new(:info_circle, class: "w-full h-full")
        end
        div do
          p(class: "text-[12.5px] font-semibold text-gray-700") { plain "Routing vs checkout display are separate" }
          p(class: "#{TYPE_CAPTION} mt-[3px] leading-snug") do
            plain "These connections control how payments are routed. What customers see on the checkout page is set in "
            a(href: settings_path(tab: "payment_methods"),
              class: "underline text-gray-500 hover:text-gray-700") { plain "Settings → Payment Methods" }
            plain "."
          end
        end
      end
    end

    def empty_state
      div(class: "#{SURFACE_CARD} flex flex-col items-center justify-center py-20 gap-4 mt-2") do
        div(class: "w-14 h-14 rounded-2xl bg-gray-100 flex items-center justify-center") do
          span(class: "flex w-6 h-6 text-gray-400") { render UI::Icon.new(:layers, class: "w-full h-full") }
        end
        div(class: "text-center") do
          p(class: TYPE_TITLE) { plain "No PSPs connected yet" }
          p(class: "#{TYPE_CAPTION} mt-1 max-w-[360px]") do
            plain "Connect Paystack or Stripe to enable intelligent multi-PSP routing."
          end
        end
        render UI::Button.new(variant: :primary,
                              href: new_developers_provider_path,
                              data: { turbo_frame: "drawer-frame" }) do
          render UI::Icon.new(:plus, class: ICON_SM)
          plain "Add PSP"
        end
      end
    end
  end
end
