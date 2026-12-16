# frozen_string_literal: true

module Developers
  class ProvidersIndexView < ApplicationComponent
    include UI::Theme

    METHOD_LABELS = {
      "mobile_money" => "MoMo",
      "card"         => "Card",
      "bank_transfer" => "Bank"
    }.freeze

    def initialize(connections:, psps:, kyb_locked: false, kyb_submitted: false,
                   access_locked: false, sandbox_mode: false, checkout_allowed: nil)
      @connections      = connections
      @psps             = psps
      @kyb_locked       = kyb_locked
      @kyb_submitted    = kyb_submitted
      @access_locked    = access_locked
      @sandbox_mode     = sandbox_mode
      @checkout_allowed = checkout_allowed || %w[mobile_money card bank_transfer]
    end

    def view_template
      render Layout::Shell.new(
        active_nav:  :psp_providers,
        title:       "PSP Providers",
        breadcrumbs: [ { label: "PSP Providers" } ]
      ) do
        render UI::PageHeader.new(
          title:    "PSP Providers",
          subtitle: @sandbox_mode ? "Connect your PSP sandbox credentials to test real routing." \
                                  : "Connect external payment providers for intelligent routing and failover."
        ) do
          unless @kyb_locked || @access_locked
            render UI::Button.new(variant: :primary,
                                  href: new_developers_provider_path,
                                  data: { turbo_frame: "drawer-frame" }) do
              render UI::Icon.new(:plus, class: ICON_SM)
              plain @sandbox_mode ? "Add sandbox PSP" : "Add PSP"
            end
          end
        end

        if @kyb_locked
          render Shared::KybFeatureGate.new(feature: :psp_providers, kyb_submitted: @kyb_submitted)
        elsif @access_locked
          render Shared::SandboxGate.new(feature: :psp_providers)
        else
          connections_table
          routing_context_note unless @connections.empty?
        end
      end
    end

    private

    def connections_table
      checkout_allowed = @checkout_allowed
      div(class: "mt-2") do
        render UI::Datatable.new(
          records:       enriched_connections,
          empty_icon:    :layers,
          empty_title:   "No PSPs connected yet",
          empty_message: "Connect Paystack or Stripe to enable intelligent multi-PSP routing.",
          empty_cta:     { label: @sandbox_mode ? "Add sandbox PSP" : "Add PSP",
                           href:  new_developers_provider_path,
                           turbo_frame: "drawer-frame",
                           icon:  :plus }
        ) do |t|
          t.column("Priority") do |c|
            div(class: "inline-flex items-center gap-1.5") do
              span(class: "w-5 h-5 rounded-full bg-gray-100 flex items-center justify-center text-[11px] font-bold text-gray-500") do
                plain c["priority"].to_s
              end
              span(class: TYPE_CAPTION) { plain c["_priority_label"] }
            end
          end

          t.column("Provider") do |c|
            p(class: TYPE_BODY_MD) { plain c["_label"] }
            p(class: TYPE_CAPTION) { plain c["provider_code"].to_s }
          end

          t.column("Mode") do |c|
            css = c["mode"] == "live" ? "#{BADGE_XS} #{STATUS_SUCCESS}" : "#{BADGE_XS} #{STATUS_NEUTRAL}"
            span(class: css) { plain (c["mode"] || "").capitalize }
          end

          t.column("Methods") do |c|
            methods = Array(c["enabled_methods"])
            div(class: "flex items-center gap-1 flex-wrap") do
              if methods.any?
                methods.each do |m|
                  live_at_checkout = checkout_allowed.include?(m)
                  if live_at_checkout
                    span(class: "#{BADGE_XS} #{STATUS_NEUTRAL}") do
                      plain METHOD_LABELS.fetch(m, m.to_s.humanize)
                    end
                  else
                    span(
                      class: "#{BADGE_XS} bg-gray-50 text-gray-300 line-through",
                      title: "#{METHOD_LABELS.fetch(m, m.humanize)} is routed here but disabled at checkout"
                    ) do
                      plain METHOD_LABELS.fetch(m, m.to_s.humanize)
                    end
                  end
                end
              else
                span(class: TYPE_CAPTION) { plain "—" }
              end
            end
          end

          t.column("Status") do |c|
            render UI::StatusBadge.new(c["status"] || "active")
          end

          t.actions do |c|
            a(href: edit_developers_provider_path(c["id"]),
              class: DROPDOWN_ITEM,
              data: { turbo_frame: "drawer-frame" }) do
              render UI::Icon.new(:edit, class: ICON_SM)
              plain "Edit"
            end
            unless c["_disabled"]
              div(class: DROPDOWN_SEP)
              a(href: deactivate_modal_developers_provider_path(c["id"]),
                class: DROPDOWN_ITEM_DANGER,
                data: { turbo_frame: "modal-frame" }) do
                render UI::Icon.new(:x, class: ICON_SM)
                plain "Disable"
              end
            end
          end
        end
      end
    end

    def enriched_connections
      sorted          = @connections.sort_by { |c| [ c["priority"].to_i, c["provider_code"].to_s ] }
      priority_counts = sorted.group_by { |c| c["priority"].to_i }.transform_values(&:count)
      sorted.map do |c|
        priority = c["priority"].to_i
        shared   = (priority_counts[priority] || 1) > 1
        psp_info = @psps.find { |p| p[:code] == c["provider_code"] } || {}
        c.merge(
          "_priority_label" => shared ? "Peer" : priority == 1 ? "Primary" : "Fallback",
          "_label"          => psp_info[:label] || c["provider_name"] || c["provider_code"].to_s.titleize,
          "_disabled"       => c["status"] == "disabled"
        )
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
            plain "These connections control how payments are processed. Which methods appear on your checkout page is determined by your "
            a(href: settings_path(tab: "checkout"),
              class: "underline text-gray-500 hover:text-gray-700") { plain "verification status" }
            plain " — a method must be enabled there before customers can select it, regardless of PSP configuration."
          end
        end
      end
    end

    def empty_state
      div(class: "#{SURFACE_CARD} flex flex-col items-center justify-center py-16 gap-3 mt-2") do
        span(class: "flex w-7 h-7 text-gray-300") { render UI::Icon.new(:layers, class: "w-full h-full") }
        div(class: "text-center") do
          p(class: "text-[13px] font-medium text-gray-500") { plain "No PSPs connected yet" }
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
