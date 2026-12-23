# frozen_string_literal: true

module PricingPlans
  class ShowView < ApplicationComponent
    include UI::Theme

    # Fee type options — no internal architecture labels; wording matches what a PSP ops
    # team would say. The underlying value (acquiring_fee / orchestration_fee) is what
    # the Core API accepts; labels are portal-only.
    FEE_TYPE_OPTIONS = [
      [ "Acquiring fee — Yagye processes and settles",           "psp_margin"        ],
      [ "Orchestration fee — merchant routes via their own PSP", "orchestration_fee" ],
      [ "Disbursement fee — outbound payout to recipient",       "disbursement_fee"  ]
    ].freeze

    # Method options carry data-fee-types so the Stimulus controller can:
    #   - hide Bank Transfer for orchestration_fee
    #   - hide all collection methods for disbursement_fee (only Disbursement shown)
    METHOD_OPTIONS = [
      { label: "Any method",    value: "",              fee_types: "psp_margin orchestration_fee" },
      { label: "Mobile Money",  value: "mobile_money",  fee_types: "psp_margin orchestration_fee" },
      { label: "Card",          value: "card",           fee_types: "psp_margin orchestration_fee" },
      { label: "Bank Transfer", value: "bank_transfer",  fee_types: "psp_margin"                   },
      { label: "Disbursement",  value: "disbursement",   fee_types: "disbursement_fee"              }
    ].freeze

    # Each provider carries data-fee-types and data-methods so the Stimulus controller
    # can filter the select without a server round-trip.
    # Native rails (MTN, Telecel, AirtelTigo) are Yagye-owned — valid for both acquiring
    # and disbursement_fee rules (they handle both inbound collections and outbound payouts).
    ALL_PROVIDER_OPTIONS = [
      { label: "MTN Mobile Money",  value: "mtn_momo_gh",          fee_types: "psp_margin disbursement_fee",  methods: "mobile_money disbursement" },
      { label: "Telecel Cash",      value: "telecel_cash_gh",       fee_types: "psp_margin disbursement_fee",  methods: "mobile_money disbursement" },
      { label: "AirtelTigo Money",  value: "airteltigo_money_gh",   fee_types: "psp_margin disbursement_fee",  methods: "mobile_money disbursement" },
      { label: "Flutterwave",       value: "flutterwave",           fee_types: "psp_margin orchestration_fee", methods: "mobile_money card"         },
      { label: "Paystack",          value: "paystack",              fee_types: "psp_margin orchestration_fee", methods: "mobile_money card"         },
      { label: "Stripe",            value: "stripe",                fee_types: "psp_margin orchestration_fee", methods: "card"                      }
    ].freeze

    PROVIDER_LABEL_MAP = ALL_PROVIDER_OPTIONS.to_h { |p| [ p[:value], p[:label] ] }.freeze

    def initialize(plan:)
      @plan = plan
    end

    def view_template
      cur     = @plan["currency"] || "GHS"
      mode    = @plan["fee_mode"] == "invoiced" ? "Invoiced monthly" : "Deducted from settlement"
      monthly = @plan["monthly_fee"].to_i
      status  = @plan["status"] || "draft"
      eff     = begin
        fmt_date(Date.parse(@plan["effective_from"].to_s)) if @plan["effective_from"]
      rescue ArgumentError, TypeError
        "—"
      end

      render Layout::Shell.new(
        active_nav:  :pricing_plans,
        title:       @plan["name"] || "Pricing Plan",
        breadcrumbs: [
          { label: "Pricing Plans", href: pricing_plans_path },
          { label: @plan["name"] || "Plan" }
        ]
      ) do
        render UI::PageHeader.new(
          title:    @plan["name"] || "Pricing Plan",
          subtitle: "v#{@plan["version"]} · #{mode}"
        ) do
          div(class: "flex items-center gap-2") do
            render UI::StatusBadge.new(status: status)
            if @plan["is_default"]
              span(class: "#{BADGE} #{STATUS_INFO}") { plain "Platform default" }
            end
            if status == "draft" && (@plan["rules"] || []).any? && can?(:update?, :pricing_plans)
              a(href: activate_modal_pricing_plan_path(@plan["id"]),
                data: { turbo_frame: "modal-frame" },
                class: BTN_PRIMARY) { plain "Activate plan" }
            end
            if status == "active" && !@plan["is_default"] && can?(:update?, :pricing_plans)
              pending   = @plan["pending_default_request"]
              scheduled = @plan["scheduled_default_change"]

              if scheduled
                # Approved, waiting for the effective date
                sched_date = begin
                  Date.parse(scheduled["scheduled_at"].to_s).strftime("%-d %b %Y")
                rescue
                  "scheduled"
                end
                span(class: "#{BADGE} #{STATUS_INFO}") { plain "Taking effect #{sched_date}" }
              elsif pending.nil?
                a(href: request_default_modal_pricing_plan_path(@plan["id"]),
                  data: { turbo_frame: "modal-frame" },
                  class: BTN_SECONDARY) { plain "Request platform default" }
              elsif pending["requested_by"] == current_user.user_code
                span(class: "#{BADGE} #{STATUS_WARNING}") { plain "Awaiting peer approval" }
              else
                div(class: "flex gap-2") do
                  a(href: approve_modal_default_request_path(pending["id"]),
                    data: { turbo_frame: "modal-frame" },
                    class: BTN_PRIMARY) { plain "Approve default" }
                  a(href: reject_modal_default_request_path(pending["id"]),
                    data: { turbo_frame: "modal-frame" },
                    class: BTN_DANGER) { plain "Reject" }
                end
              end
            end
          end
        end

        render UI::Grid.new(columns: :sidebar) do
          # ── Left: rate card + add rule form ──────────────────────────────────
          div(class: "flex flex-col gap-5") do
            render UI::Card.new do |c|
              c.header("Rate card")
              c.body(padding: false) do
                render UI::PricingRateCard.new(plan: @plan)
              end
            end

            add_rule_form if can?(:update?, :pricing_plans)
          end

          # ── Right: plan metadata + rules list ────────────────────────────────
          div(class: "flex flex-col gap-5") do
            render UI::Card.new do |c|
              c.header("Plan details", icon: :tag)
              c.body(padding: false) do
                render UI::DetailList.new do |list|
                  list.row("Version",      "v#{@plan["version"]}")
                  list.row("Status") { render UI::StatusBadge.new(status: status) }
                  list.row("Platform default") do
                    if @plan["is_default"]
                      count = @plan["affected_count"]
                      count_note = count ? " · #{count} merchant#{"s" if count != 1} on this rate" : ""
                      span(class: "#{BADGE} #{STATUS_INFO}") { plain "Yes — applies to unassigned merchants#{count_note}" }
                    elsif (sched = @plan["scheduled_default_change"])
                      sched_date = begin
                        Date.parse(sched["scheduled_at"].to_s).strftime("%-d %b %Y")
                      rescue
                        "—"
                      end
                      span(class: "#{BADGE} #{STATUS_WARNING}") { plain "Scheduled from #{sched_date}" }
                    else
                      plain "No"
                    end
                  end
                  if @plan["is_default"] && @plan["set_default_by"]
                    sdb = @plan["set_default_by"]
                    sda = begin
                      fmt_date(Date.parse(@plan["set_default_at"].to_s)) if @plan["set_default_at"]
                    rescue ArgumentError, TypeError
                      nil
                    end
                    label = sdb.start_with?("seed:") ? "Infrastructure bootstrap" : sdb
                    list.row("Applied by") { plain [label, sda].compact.join(" on ") }
                  end
                  if (sched = @plan["scheduled_default_change"])
                    sched_date = begin
                      Date.parse(sched["scheduled_at"].to_s).strftime("%-d %B %Y")
                    rescue
                      "—"
                    end
                    list.row("Scheduled change") do
                      p(class: TYPE_CAPTION) do
                        plain "Approved by #{sched["approved_by"]}. This plan becomes the platform default on "
                        strong { plain sched_date }
                        plain "."
                      end
                    end
                  end
                  list.row("Currency",     cur)
                  list.row("Fee mode",     mode)
                  list.row("Monthly fee",  monthly.positive? ? format_money(monthly, currency: cur) : "None")
                  list.row("Active from",  eff || "—")
                  list.row("Created by",   @plan["created_by"] || "—")
                  list.row("Activated by", @plan["activated_by"] || "—")
                end
              end
            end

            rules_list_card
          end
        end
      end
    end

    private

    def add_rule_form
      cur = @plan["currency"] || "GHS"

      render UI::Card.new do |c|
        c.header("Add rule", icon: :plus)
        c.body do
          form(action: pricing_plan_rules_path(@plan["id"]), method: "post",
               data: { controller: "pricing-rule-form" }) do
            input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)

            div(class: "flex flex-col gap-4") do
              div do
                label(class: "block #{TYPE_MICRO} text-gray-500 font-medium mb-1.5") { plain "Fee type" }
                select(name: "fee_kind", class: input_cls,
                       data: { pricing_rule_form_target: "feeType",
                               action: "change->pricing-rule-form#filter" }) do
                  FEE_TYPE_OPTIONS.each { |(lbl, val)| option(value: val) { plain lbl } }
                end
                p(class: "#{TYPE_MICRO} text-gray-400 mt-1") do
                  plain "Acquiring: Yagye collects and settles. " \
                        "Orchestration: merchant routes via their own PSP. " \
                        "Disbursement: outbound payout to a recipient (charged to the paying merchant)."
                end
              end

              div do
                label(class: "block #{TYPE_MICRO} text-gray-500 font-medium mb-1.5") { plain "Payment method" }
                select(name: "method", class: input_cls,
                       data: { pricing_rule_form_target: "method",
                               action: "change->pricing-rule-form#filter" }) do
                  METHOD_OPTIONS.each do |opt|
                    attrs = { value: opt[:value] }
                    attrs[:data] = { fee_types: opt[:fee_types] } if opt[:fee_types].present?
                    option(**attrs) { plain opt[:label] }
                  end
                end
              end

              div do
                label(class: "block #{TYPE_MICRO} text-gray-500 font-medium mb-1.5") { plain "Provider (optional)" }
                select(name: "provider_code", class: input_cls,
                       data: { pricing_rule_form_target: "provider" }) do
                  option(value: "") { plain "Any provider (catch-all)" }
                  ALL_PROVIDER_OPTIONS.each do |p|
                    option(value: p[:value],
                           data: { fee_types: p[:fee_types], methods: p[:methods] }) { plain p[:label] }
                  end
                end
                p(class: "#{TYPE_MICRO} text-gray-400 mt-1") do
                  plain "Provider-specific rules take priority over method-level catch-all rules of the same type."
                end
              end

              div(class: "grid grid-cols-2 gap-3") do
                rate_field("Rate (%)", "percentage_pct", "1.75")
                rate_field("Fixed fee (#{cur})", "fixed_amount", "0.50")
              end
              div(class: "grid grid-cols-2 gap-3") do
                rate_field("Min charge (#{cur})", "minimum_fee", "0.50")
                rate_field("Cap (#{cur})", "maximum_fee", "50.00")
              end

              div(class: "flex justify-end pt-1") do
                render UI::Button.new(variant: :primary, type: "submit") { plain "Add rule" }
              end
            end
          end
        end
      end
    end

    def rules_list_card
      rules = @plan["rules"] || []
      return if rules.empty?

      render UI::Card.new do |c|
        c.header("Rules (#{rules.size})", icon: :list)
        c.body(padding: false) do
          div(class: "divide-y divide-gray-50") do
            rules.each { |r| rule_row(r) }
          end
        end
      end
    end

    def rule_row(r)
      cur          = @plan["currency"] || "GHS"
      method_label = r["method"] ? r["method"].tr("_", " ").split.map(&:capitalize).join(" ") : "All methods"
      prov_label   = r["provider_code"]&.then { |c| PROVIDER_LABEL_MAP[c] || c } || "All providers"
      pct          = r["percentage_bps"].to_i
      pct_label    = pct.positive? ? "#{sprintf('%.4f', pct / 100.0).sub(/0+$/, '').sub(/\.$/, '.0')}%" : "—"
      rule_ref     = r["id"].to_s.first(8)

      fee_kind    = r["fee_kind"] || "psp_margin"
      kind_label  = case fee_kind
                    when "orchestration_fee" then "Orchestration"
                    when "disbursement_fee"  then "Disbursement"
                    else                          "Acquiring"
                    end
      kind_css    = case fee_kind
                    when "orchestration_fee" then STATUS_INFO
                    when "disbursement_fee"  then STATUS_WARNING
                    else                          STATUS_NEUTRAL
                    end

      div(class: "flex items-center gap-3 px-5 py-3.5") do
        div(class: "flex-1 min-w-0") do
          div(class: "flex items-center gap-2 flex-wrap") do
            p(class: TYPE_BODY_MD) { plain "#{method_label} · #{prov_label}" }
            span(class: "#{BADGE_XS} #{kind_css}") { plain kind_label }
          end
          p(class: TYPE_CAPTION) do
            parts = [ pct_label ]
            parts << "#{format_money(r["fixed_amount"].to_i, currency: cur)} fixed" if r["fixed_amount"].to_i > 0
            plain parts.join(" + ")
          end
        end
        span(class: "#{BADGE} #{STATUS_NEUTRAL} #{TYPE_MONO} shrink-0") { plain rule_ref }
      end
    end

    def rate_field(label_text, name, placeholder)
      div do
        label(class: "block #{TYPE_MICRO} text-gray-500 font-medium mb-1.5") { plain label_text }
        input(type: "text", name: name, placeholder: placeholder, class: input_cls)
      end
    end

    def input_cls
      "w-full border border-gray-200 rounded-xl px-3.5 py-2.5 text-[13px] text-gray-800 " \
        "bg-white focus:outline-none focus:ring-2 focus:ring-indigo-500/20 focus:border-indigo-400"
    end
  end
end
