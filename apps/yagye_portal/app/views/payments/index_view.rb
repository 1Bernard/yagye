# frozen_string_literal: true

module Payments
  class IndexView < ApplicationComponent
    include UI::Theme

    def initialize(payments:, pagy:, stats: {}, show_merchant: false,
                   can_view_pii: false, can_export: false,
                   status_filter: nil, method_filter: nil, provider_filter: nil,
                   mode_filter: nil, from: nil, to: nil, query: nil,
                   payments_stream_key: nil, filters_conditions: nil)
      @payments            = payments
      @pagy                = pagy
      @stats               = stats
      @show_merchant       = show_merchant
      @can_view_pii        = can_view_pii
      @can_export          = can_export
      @status_filter       = status_filter
      @method_filter       = method_filter
      @provider_filter     = provider_filter
      @mode_filter         = mode_filter
      @from                = from
      @to                  = to
      @query               = query
      @payments_stream_key = payments_stream_key
      @filters_conditions  = Array(filters_conditions)
    end

    def view_template
      render Layout::Shell.new(
        active_nav:  :payments,
        title:       "Payments",
        breadcrumbs: [ { label: "Payments" } ]
      ) do
        render UI::PageHeader.new(
          title:    "Payments",
          subtitle: "All transactions processed through your account."
        ) do
          mode_segmented_control if @show_merchant
        end
        stat_band
        payments_table
      end
    end

    private

    def stat_band
      cleared = @stats[:volume_mtd].to_i
      ref_amt = @stats[:refunded_mtd].to_i
      ccy     = @stats[:volume_currency] || "GHS"
      txn_mtd = @stats[:transactions_mtd].to_i
      ref_cnt = @stats[:refunded_count_mtd].to_i
      pending = @stats[:pending].to_i
      failed  = @stats[:failed].to_i

      vol_sub = if ref_amt > 0
        "Cleared volume (#{format_money(ref_amt, currency: ccy)} refunded)"
      else
        "Cleared volume this month"
      end

      render UI::Grid.new(columns: 4) do
        stat_cell("Volume (MTD)",       format_money(cleared, currency: ccy), sub: vol_sub)
        stat_cell("Transactions (MTD)", number_with_delimiter(txn_mtd),       sub: ref_cnt.zero? ? "Total payments this month" : "#{ref_cnt} refunded this month")
        stat_cell("Pending",            number_with_delimiter(pending),        sub: pending.zero? ? "All payments settled" : "Awaiting confirmation")
        stat_cell("Failed",             number_with_delimiter(failed),         sub: failed.zero? ? "Zero failures recorded" : "Failed attempts (MTD)")
      end
    end

    def payments_table
      can_view_pii         = @can_view_pii
      show_merchant        = @show_merchant
      offset               = @pagy.offset
      payments_stream_key  = @payments_stream_key

      raw safe(turbo_stream_from(payments_stream_key)) if payments_stream_key

      render UI::Datatable.new(records: @payments, pagy: @pagy, empty_message: empty_message) do |t|
        t.header { toolbar_content }

        t.column("#", class: "text-gray-400 tabular-nums text-right w-8") do |_, i|
          plain((offset + i + 1).to_s)
        end
        if show_merchant
          t.column("Merchant") do |p|
            raw_name   = p.respond_to?(:merchant_name) ? p.merchant_name.to_s : ""
            code       = p.merchant_code.to_s
            name       = (raw_name.present? && raw_name != code) ? raw_name : PortalMerchant.display_name_for(code)
            short_code = PortalMerchant.short_code(code)
            display    = (name.present? && name != code) ? name : short_code
            div do
              span(class: "text-[13px] font-medium text-gray-800") { plain display }
              if name.present? && name != code
                span(class: "block text-[11px] text-gray-400 font-mono mt-px", title: code) { plain short_code }
              end
            end
          end
        end
        t.column("Amount", class: "text-right tabular-nums") do |p|
          div do
            span(class: "font-semibold text-gray-900") { plain p.formatted_amount }
            if p.has_fee?
              span(class: "block text-[11px] text-gray-400 mt-px") do
                plain "Fee #{p.formatted_fee_amount}"
              end
              span(class: "block text-[11px] text-gray-500 font-medium mt-px") do
                plain "Net #{p.formatted_net_amount}"
              end
            end
          end
        end
        t.column("Customer") do |p|
          if can_view_pii
            email  = p.customer_email.presence
            msisdn = p.masked_msisdn
            if email || msisdn
              div do
                span(class: "block text-[13px] text-gray-800") { plain email } if email
                span(class: "block text-[11.5px] text-gray-400 font-mono mt-px") { plain msisdn } if msisdn
              end
            else
              plain "—"
            end
          else
            masked_email = p.customer_email&.gsub(/.(?=.*@)/, "•")
            msisdn       = p.masked_msisdn
            if msisdn || masked_email
              div do
                span(class: "block text-[13px] text-gray-800 font-mono") { plain msisdn } if msisdn
                span(class: "block text-[11.5px] text-gray-400 mt-px") { plain masked_email } if masked_email
              end
            else
              plain "—"
            end
          end
        end
        t.column("Method") do |p|
          mode_cls = case p.mode
          when "live"       then "text-green-700 bg-green-50"
          when "sandbox"    then "text-amber-700 bg-amber-50"
          else                   "text-gray-500 bg-gray-100"
          end
          div do
            div(class: "flex items-center gap-1.5") do
              if (logo = p.method_logo)
                div(class: "w-9 h-5 rounded border border-gray-200 dark:border-white/10 bg-white flex items-center justify-center flex-shrink-0 px-1 overflow-hidden") do
                  img(src: asset_path(logo), alt: "", class: "max-h-full max-w-full object-contain")
                end
              else
                span(class: "w-3.5 h-3.5 text-gray-400 flex-shrink-0") do
                  render UI::Icon.new(p.method_icon, class: "w-full h-full")
                end
              end
              span(class: TYPE_BODY_MD) { plain p.method_type_label }
            end
            provider_detail = p.method_label if p.method_label != p.method_type_label
            detail = provider_detail || p.external_psp_label
            if detail
              span(class: "block text-[10.5px] text-gray-400 mt-px") { plain detail }
            end
            if show_merchant && p.mode.present?
              span(class: "inline-flex items-center px-[5px] py-px rounded text-[10px] font-semibold capitalize #{mode_cls} mt-[3px]") do
                plain p.mode
              end
            end
          end
        end
        t.column("Reference", class: "font-mono text-[11.5px]") do |p|
          plain(p.reference.presence || p.core_payment_id&.first(12) || "—")
        end
        t.column("Status") do |p|
          div(id: "payment-status-#{p.id}") { render UI::StatusBadge.new(status: p.status) }
        end
        t.column("Created") { |p| fmt_datetime(p.created_at) }

        t.actions do |p|
          a(href: payment_path(p), class: DROPDOWN_ITEM) do
            render UI::Icon.new(:eye, class: ICON_SM)
            plain "View"
          end
        end
      end
    end

    # ── Toolbar ───────────────────────────────────────────────────────────────

    def toolbar_content
      vqb_active   = @filters_conditions.any? { |c| c["field"].present? || c[:field].present? }
      filter_count = [ @status_filter.present?, @method_filter.present?,
                       @from.present?, @to.present?, vqb_active ].count(true)

      form(action: payments_path, method: "get",
           data: { controller: "filter-form", filter_form_target: "form" }) do
        input(type: "hidden", name: "mode", value: @mode_filter) if @mode_filter.present?
        div(class: FILTER_SEARCH_WRAP) do
          span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
            render UI::Icon.new(:search, class: "w-full h-full")
          end
          input(type: "search", name: "q", value: @query,
                placeholder: "Search reference or customer…",
                class: FILTER_SEARCH_INPUT)
        end
      end

      div(class: "flex items-center gap-2") do
        export_dropdown if @can_export
        filter_btn(filter_count)
      end
    end

    def export_dropdown
      base = { q: @query, status: @status_filter, method: @method_filter,
               from: @from, to: @to, mode: @mode_filter }.reject { |_, v| v.blank? }

      div(class: "relative", data: { controller: "dropdown" }) do
        button(type: "button",
               class: "inline-flex items-center gap-[5px] px-3 h-8 border border-gray-200 rounded-[9px] " \
                      "text-[12.5px] font-medium text-gray-600 bg-white cursor-pointer transition-colors " \
                      "hover:border-gray-400 hover:text-gray-800",
               data: { action: "click->dropdown#toggle" }) do
          render UI::Icon.new(:download, class: "w-3 h-3")
          plain "Export"
          render UI::Icon.new(:chev, class: "w-3 h-3 ml-px text-gray-400")
        end
        div(class: "#{DROPDOWN_MENU} top-full mt-1 right-0 min-w-[170px]",
            data: { dropdown_target: "menu" }) do
          p(class: DROPDOWN_TITLE) { plain "Export as" }
          a(href: payments_path(base.merge(format: :csv)),  class: DROPDOWN_ITEM) do
            render UI::Icon.new(:file, class: ICON_SM)
            plain "CSV"
          end
          a(href: payments_path(base.merge(format: :xlsx)), class: DROPDOWN_ITEM) do
            render UI::Icon.new(:file, class: ICON_SM)
            plain "Excel (.xlsx)"
          end
          a(href: payments_path(base.merge(format: :pdf)),  class: DROPDOWN_ITEM) do
            render UI::Icon.new(:file, class: ICON_SM)
            plain "PDF"
          end
        end
      end
    end

    def filter_btn(filter_count)
      a(href: filter_payments_path(q: @query, status: @status_filter,
                                   method: @method_filter, provider: @provider_filter,
                                   from: @from, to: @to,
                                   filters: @filters_conditions.presence),
        class: "inline-flex items-center gap-[5px] px-3 h-8 border rounded-[9px] " \
               "text-[12.5px] font-medium bg-white cursor-pointer transition-colors no-underline " \
               "#{filter_count > 0 ? 'border-gray-400 text-gray-900' : 'border-gray-200 text-gray-600'} " \
               "hover:border-gray-400",
        data: { turbo_frame: "drawer-frame" }) do
        render UI::Icon.new(:filter, class: "w-3 h-3")
        plain "Filters"
        if filter_count > 0
          span(class: "ml-[2px] inline-flex items-center justify-center w-4 h-4 rounded-full " \
                      "text-white text-[9px] font-bold leading-none",
               style: "background:#{BRAND}") do
            plain filter_count.to_s
          end
        end
      end
    end

    def mode_segmented_control
      active_mode = @mode_filter.presence || "live"
      base = { q: @query, status: @status_filter, method: @method_filter,
               provider: @provider_filter, from: @from, to: @to }.reject { |_, v| v.blank? }
      options = [
        [ "Live",       "live",       "#16a34a" ],
        [ "Simulation", "simulation", "#d97706" ],
        [ "All modes",  "all",        nil ]
      ]

      div(class: "inline-flex items-center bg-gray-100 p-[3px] rounded-[10px] gap-[2px]") do
        options.each do |(label, val, dot_color)|
          active = active_mode == val
          cls = "inline-flex items-center gap-1.5 px-3 h-7 rounded-[8px] text-[12px] font-semibold no-underline transition-all "
          cls += active ? "bg-white text-gray-900 shadow-sm" : "text-gray-500 hover:text-gray-800"
          a(href: payments_path(base.merge(mode: val)), class: cls) do
            if dot_color
              span(style: "width:6px;height:6px;border-radius:50%;background:#{dot_color};flex-shrink:0")
            end
            plain label
          end
        end
      end
    end

    def empty_message
      if @status_filter.present? || @method_filter.present? || @query.present?
        "No payments match those filters."
      else
        "Payments will appear here once transactions are processed."
      end
    end
  end
end
