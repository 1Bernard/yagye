# frozen_string_literal: true

module Payments
  class IndexView < ApplicationComponent
    include UI::Theme

    def initialize(payments:, pagy:, stats: {}, show_merchant: false,
                   can_view_pii: false, can_export: false,
                   status_filter: nil, method_filter: nil, provider_filter: nil,
                   mode_filter: nil, from: nil, to: nil,
                   date_op: nil, date_last_n: nil, date_last_unit: nil,
                   currency_filter: nil, risk_filter: nil, amount_min: nil, amount_max: nil,
                   query: nil, payments_stream_key: nil, filters_conditions: nil, saved_filters: [])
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
      @date_op             = date_op
      @date_last_n         = date_last_n
      @date_last_unit      = date_last_unit
      @currency_filter     = currency_filter
      @risk_filter         = risk_filter
      @amount_min          = amount_min
      @amount_max          = amount_max
      @query               = query
      @payments_stream_key = payments_stream_key
      @filters_conditions  = Array(filters_conditions)
      @saved_filters       = Array(saved_filters)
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
      cleared      = @stats[:volume_mtd].to_i
      ref_amt      = @stats[:refunded_mtd].to_i
      ccy          = @stats[:volume_currency] || "GHS"
      txn_mtd      = @stats[:transactions_mtd].to_i
      ref_cnt      = @stats[:refunded_count_mtd].to_i
      pending      = @stats[:pending].to_i
      failed       = @stats[:failed].to_i
      escrow_count = @stats[:escrow_held_count].to_i
      escrow_amt   = @stats[:escrow_held_amount].to_i

      vol_sub = if ref_amt > 0
        "Cleared volume (#{format_money(ref_amt, currency: ccy)} refunded)"
      else
        "Cleared volume this month"
      end

      pending_sub = if escrow_count.positive?
        "#{format_money(escrow_amt, currency: ccy)} in escrow or dispute"
      elsif pending.zero?
        "All payments settled"
      else
        "Awaiting confirmation"
      end

      render UI::Grid.new(columns: 4) do
        stat_cell("Volume (MTD)",       format_money(cleared, currency: ccy), sub: vol_sub)
        stat_cell("Transactions (MTD)", number_with_delimiter(txn_mtd),       sub: ref_cnt.zero? ? "Cleared payments this month" : "#{ref_cnt} refunded this month")
        stat_cell("Pending",            number_with_delimiter(pending),        sub: pending_sub)
        stat_cell("Failed",             number_with_delimiter(failed),         sub: failed.zero? ? "Zero failures this month" : "Failed attempts this month")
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
        t.sub_header { active_filter_chips }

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
                div(class: "w-9 h-5 rounded bg-white flex items-center justify-center flex-shrink-0 px-1 overflow-hidden") do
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
      return unless show_toolbar_controls?

      div(class: "flex items-center gap-2 flex-1 min-w-0") do
        form(action: payments_path, method: "get",
             class: "flex-shrink-0",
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

        if @saved_filters.any?
          div(class: "h-4 w-px bg-gray-200 flex-shrink-0")
          div(class: "flex items-center gap-1.5 flex-wrap min-w-0") do
            @saved_filters.each { |sf| saved_view_chip(sf) }
          end
        end
      end

      div(class: "flex items-center gap-2 flex-shrink-0") do
        export_dropdown if @can_export
        render UI::FilterPopover.new(
          action:         payments_path,
          status:         @status_filter,
          method:         @method_filter,
          provider:       @provider_filter,
          from:           @from,
          to:             @to,
          date_op:        @date_op,
          date_last_n:    @date_last_n,
          date_last_unit: @date_last_unit,
          currency:       @currency_filter,
          risk:           @risk_filter,
          amount_min:     @amount_min,
          amount_max:     @amount_max,
          query:          @query,
          mode:           @mode_filter,
          vqb_conditions: @filters_conditions,
          show_advanced:  @show_merchant,
          merchant:       !@show_merchant,
          saved_filters:  @saved_filters
        )
      end
    end

    def saved_view_chip(sf)
      filter_params = sf.filters.symbolize_keys.merge(@query.present? ? { q: @query } : {})
      is_active     = sf.filters.any? && sf.filters.all? { |k, v| params[k.to_s].to_s == v.to_s }

      div(class: "inline-flex items-center h-8 pl-3 pr-1 rounded-[9px] border text-[12.5px] font-medium " \
                 "transition-colors flex-shrink-0 max-w-[160px] " \
                 "#{is_active ? 'border-gray-400 text-gray-900 bg-white' : 'border-gray-200 text-gray-600 bg-white hover:border-gray-400 hover:text-gray-800'}") do
        a(href: payments_path(filter_params),
          class: "truncate no-underline text-inherit leading-none") do
          plain sf.name
        end
        a(href: settings_remove_saved_filter_path(SecureId.encode(sf)),
          data: { turbo_method: "delete", turbo_confirm: "Remove \"#{sf.name}\"?" },
          class: "ml-1.5 flex w-5 h-5 items-center justify-center rounded-[5px] flex-shrink-0 " \
                 "text-gray-300 hover:text-gray-500 hover:bg-gray-100 transition-colors no-underline") do
          span(class: "flex w-[9px] h-[9px]") { render UI::Icon.new(:x, class: "w-full h-full") }
        end
      end
    end

    def export_dropdown
      export_params = {
        mode:          @mode_filter,
        status:        @status_filter,
        method:        @method_filter,
        provider:      @provider_filter,
        from:          @from,
        to:            @to,
        date_op:       @date_op,
        date_last_n:   @date_last_n,
        date_last_unit: @date_last_unit,
        currency:      @currency_filter,
        risk:          @risk_filter,
        amount_min:    @amount_min,
        amount_max:    @amount_max
      }.reject { |_, v| v.blank? }

      a(href: new_payments_export_path(export_params),
        data: { turbo_frame: "modal-frame" },
        class: "inline-flex items-center gap-[5px] px-3 h-8 border border-gray-200 rounded-[9px] " \
               "text-[12.5px] font-medium text-gray-600 bg-white cursor-pointer transition-colors " \
               "no-underline hover:border-gray-400 hover:text-gray-800") do
        render UI::Icon.new(:download, class: "w-3 h-3")
        plain "Export"
      end
    end

    def active_filter_chips
      render UI::FilterActiveChips.new(
        status:         @status_filter,
        method:         @method_filter,
        provider:       @provider_filter,
        from:           @from,
        to:             @to,
        date_op:        @date_op,
        date_last_n:    @date_last_n,
        date_last_unit: @date_last_unit,
        currency:       @currency_filter,
        risk:           @risk_filter,
        amount_min:     @amount_min,
        amount_max:     @amount_max,
        vqb_conditions: @filters_conditions,
        remove_hrefs:   chip_remove_hrefs
      )
    end

    def chip_remove_hrefs
      base = { q: @query, mode: @mode_filter }.reject { |_, v| v.blank? }
      all  = base.merge(
        status:         @status_filter,
        method:         @method_filter,
        provider:       @provider_filter,
        from:           @from,
        to:             @to,
        date_op:        @date_op,
        date_last_n:    @date_last_n,
        date_last_unit: @date_last_unit,
        currency:       @currency_filter,
        risk:           @risk_filter,
        amount_min:     @amount_min,
        amount_max:     @amount_max,
        filters:        @filters_conditions.presence
      ).reject { |_, v| v.blank? }

      without = ->(omit) { payments_path(all.reject { |k, _| Array(omit).include?(k) }) }

      {
        status:   without.call(:status),
        method:   without.call(:method),
        provider: without.call(:provider),
        date:     without.call(%i[from to date_op date_last_n date_last_unit]),
        currency: without.call(:currency),
        risk:     without.call(:risk),
        amount:   without.call(%i[amount_min amount_max]),
        advanced: without.call(:filters),
        clear:    payments_path(base)
      }
    end

    def mode_segmented_control
      base = { q: @query, status: @status_filter, method: @method_filter,
               provider: @provider_filter, from: @from, to: @to }.reject { |_, v| v.blank? }
      render UI::ModeIndicator.new(
        active:   @mode_filter.presence || "live",
        href_for: ->(val) { payments_path(base.merge(mode: val)) }
      )
    end

    def empty_message
      if @status_filter.present? || @method_filter.present? || @query.present?
        "No payments match those filters."
      else
        "Payments will appear here once transactions are processed."
      end
    end

    def show_toolbar_controls?
      filters_active? || @pagy.count > 0
    end

    def filters_active?
      [@status_filter, @method_filter, @provider_filter, @mode_filter, @from, @to,
       @currency_filter, @risk_filter, @amount_min, @amount_max, @query,
       @date_op, @date_last_n].any?(&:present?) || @filters_conditions.any?
    end
  end
end
