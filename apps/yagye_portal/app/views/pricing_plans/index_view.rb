# frozen_string_literal: true

module PricingPlans
  class IndexView < ApplicationComponent
    include UI::Theme

    TABS = [
      { key: "all",      label: "All"      },
      { key: "draft",    label: "Draft"    },
      { key: "active",   label: "Active"   },
      { key: "archived", label: "Archived" }
    ].freeze

    def initialize(plans: [], tab: "all", query: nil, stats: {}, pending_requests: [], activation_pending: [])
      @plans              = plans
      @tab                = tab
      @query              = query
      @stats              = stats
      @pending_requests   = pending_requests
      @activation_pending = activation_pending
    end

    def view_template
      render Layout::Shell.new(
        active_nav:  :pricing_plans,
        title:       "Pricing Plans",
        breadcrumbs: [ { label: "Pricing Plans" } ]
      ) do
        render UI::PageHeader.new(
          title:    "Pricing Plans",
          subtitle: "Global rate plans assigned to merchants at transaction time."
        ) do
          render UI::Button.new(variant: :primary, href: new_pricing_plan_path,
                               data: { turbo_frame: "drawer-frame" }) do
            render UI::Icon.new(:plus, class: "w-[14px] h-[14px]")
            plain "New plan"
          end
        end

        activation_pending_banner if @activation_pending.any?
        pending_requests_banner if @pending_requests.any?
        stat_band
        tab_bar
        plans_table
      end
    end

    private

    def activation_pending_banner
      div(class: "mb-4 rounded-xl border border-indigo-200 bg-indigo-50 px-4 py-3") do
        div(class: "flex items-start gap-3") do
          span(class: "mt-0.5 text-indigo-500 shrink-0") { render UI::Icon.new(:check_circle, class: "w-4 h-4") }
          div(class: "flex-1 min-w-0") do
            p(class: "#{TYPE_BODY_MD} font-medium text-indigo-800") do
              plain "#{@activation_pending.size} draft #{"plan".pluralize(@activation_pending.size)} awaiting your activation approval"
            end
            div(class: "mt-2 flex flex-col gap-1.5") do
              @activation_pending.each do |plan|
                div(class: "flex items-center justify-between gap-4") do
                  p(class: "#{TYPE_CAPTION} text-indigo-700") do
                    plain "\"#{plan["name"]}\" v#{plan["version"]} — created by #{plan["created_by"]}"
                  end
                  a(href: pricing_plan_path(plan["id"]),
                    class: "text-xs font-medium text-indigo-600 hover:underline shrink-0") { plain "Review & activate" }
                end
              end
            end
          end
        end
      end
    end

    def pending_requests_banner
      pending   = @pending_requests.select { |r| r["status"] == "pending" }
      scheduled = @pending_requests.select { |r| r["status"] == "approved" }

      div(class: "mb-4 flex flex-col gap-3") do
        if pending.any?
          div(class: "rounded-xl border border-amber-200 bg-amber-50 px-4 py-3") do
            div(class: "flex items-start gap-3") do
              span(class: "mt-0.5 text-amber-500 shrink-0") { render UI::Icon.new(:clock, class: "w-4 h-4") }
              div(class: "flex-1 min-w-0") do
                p(class: "#{TYPE_BODY_MD} font-medium text-amber-800") do
                  plain "#{pending.size} platform-default #{"change".pluralize(pending.size)} awaiting peer approval"
                end
                div(class: "mt-2 flex flex-col gap-1.5") do
                  pending.each do |req|
                    is_own_request = req["requested_by_code"] == current_user.user_code
                    div(class: "flex items-center justify-between gap-4") do
                      p(class: "#{TYPE_CAPTION} text-amber-700") do
                        plain "\"#{req["plan_name"]}\" — requested by #{req["requested_by_name"]}"
                      end
                      div(class: "flex gap-2 shrink-0") do
                        unless is_own_request
                          a(href: approve_modal_default_request_path(req["id"]),
                            data: { turbo_frame: "modal-frame" },
                            class: "text-xs font-medium text-indigo-600 hover:underline") { plain "Approve" }
                          a(href: reject_modal_default_request_path(req["id"]),
                            data: { turbo_frame: "modal-frame" },
                            class: "text-xs font-medium text-red-600 hover:underline") { plain "Reject" }
                        end
                        a(href: pricing_plan_path(req["plan_id"]),
                          class: "text-xs font-medium text-gray-500 hover:underline") { plain "View plan" }
                      end
                    end
                  end
                end
              end
            end
          end
        end

        if scheduled.any?
          div(class: "rounded-xl border border-blue-200 bg-blue-50 px-4 py-3") do
            div(class: "flex items-start gap-3") do
              span(class: "mt-0.5 text-blue-500 shrink-0") { render UI::Icon.new(:calendar, class: "w-4 h-4") }
              div(class: "flex-1 min-w-0") do
                p(class: "#{TYPE_BODY_MD} font-medium text-blue-800") do
                  plain "#{scheduled.size} approved platform-default #{"change".pluralize(scheduled.size)} pending activation"
                end
                div(class: "mt-2 flex flex-col gap-1.5") do
                  scheduled.each do |req|
                    sched_date = begin
                      Date.parse(req["scheduled_at"].to_s).strftime("%-d %b %Y")
                    rescue
                      "—"
                    end
                    div(class: "flex items-center justify-between gap-4") do
                      p(class: "#{TYPE_CAPTION} text-blue-700") do
                        plain "\"#{req["plan_name"]}\" — takes effect #{sched_date} · approved by #{req["approved_by"]}"
                      end
                      a(href: pricing_plan_path(req["plan_id"]),
                        class: "text-xs font-medium text-blue-600 hover:underline shrink-0") { plain "View plan" }
                    end
                  end
                end
              end
            end
          end
        end
      end
    end

    def stat_band
      render UI::Grid.new(columns: 4) do
        stat_cell("Total plans", @stats[:total].to_s,    sub: "Configured pricing schedules")
        stat_cell("Active",      @stats[:active].to_s,   sub: "Currently published and live")
        stat_cell("Draft",       @stats[:draft].to_s,    sub: "Unpublished draft versions")
        stat_cell("Archived",    @stats[:archived].to_s, sub: "Superseded historical plans")
      end
    end

    def tab_bar
      render UI::Tabs.new do |t|
        TABS.each do |tab|
          t.tab tab[:label],
                href:   pricing_plans_path(tab: tab[:key]),
                active: @tab == tab[:key]
        end
      end
    end

    def plans_table
      render UI::Datatable.new(
        records:       @plans,
        empty_message: empty_message,
        empty_icon:    :tag
      ) do |t|
        t.header { toolbar }

        t.column("Plan") do |p|
          div do
            div(class: "flex items-center gap-2") do
              span(class: TYPE_BODY_MD) { plain p["name"] || "—" }
              span(class: "#{BADGE_XS} #{STATUS_INFO}") { plain "Default" } if p["is_default"]
            end
            span(class: "block #{TYPE_MONO} text-gray-400 mt-px") { plain "v#{p["version"]}" } if p["version"]
          end
        end

        t.column("Status") do |p|
          render UI::StatusBadge.new(status: p["status"] || "draft")
        end

        t.column("Currency") { |p| plain(p["currency"] || "—") }

        t.column("Fee mode") do |p|
          mode = p["fee_mode"] == "invoiced" ? "Invoiced" : "Deducted"
          span(class: "#{BADGE} #{p["fee_mode"] == 'invoiced' ? STATUS_INFO : STATUS_SUCCESS}") { plain mode }
        end

        t.column("Monthly fee", class: "text-right tabular-nums") do |p|
          cur     = p["currency"] || "GHS"
          monthly = p["monthly_fee"].to_i
          plain(monthly.positive? ? format_money(monthly, currency: cur) : "—")
        end

        t.column("Active from") do |p|
          eff = begin
            fmt_date(Date.parse(p["effective_from"].to_s)) if p["effective_from"]
          rescue ArgumentError, TypeError
            nil
          end
          plain(eff || "—")
        end

        t.column("Created by") { |p| plain(p["created_by"] || "—") }

        t.actions do |p|
          a(href: pricing_plan_path(p["id"]), class: DROPDOWN_ITEM) do
            render UI::Icon.new(:eye, class: ICON_SM)
            plain "View"
          end
        end
      end
    end

    def toolbar
      form(action: pricing_plans_path, method: "get",
           data: { controller: "filter-form", filter_form_target: "form" }) do
        input(type: "hidden", name: "tab", value: @tab)
        div(class: FILTER_SEARCH_WRAP) do
          span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
            render UI::Icon.new(:search, class: "w-full h-full")
          end
          input(type: "search", name: "q", value: @query,
                placeholder: "Search by name…",
                class: FILTER_SEARCH_INPUT,
                data: { action: "input->filter-form#submit" })
        end
      end
    end

    def empty_message
      case @tab
      when "draft"    then "No draft plans."
      when "active"   then "No active plans yet. Activate a draft plan to make it assignable."
      when "archived" then "No archived plans."
      else
        @query.present? ? "No plans match your search." : "No pricing plans yet."
      end
    end
  end
end
