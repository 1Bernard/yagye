# frozen_string_literal: true

module Merchants
  class IndexView < ApplicationComponent
    include UI::Theme

    def initialize(merchants: [], pagy: nil, status: nil, query: nil, country: nil,
                   from: nil, to: nil, mode: nil, view: "list", stats: {}, mtd_volumes: {})
      @merchants   = merchants
      @pagy        = pagy
      @status      = status
      @query       = query
      @country     = country
      @from        = from
      @to          = to
      @mode        = mode
      @view        = view
      @stats       = stats
      @mtd_volumes = mtd_volumes
    end

    def view_template
      render Layout::Shell.new(
        active_nav: :merchants,
        title:      "Merchants",
        breadcrumbs: [ { label: "Merchants" } ]
      ) do
        render UI::PageHeader.new(title: "Merchants", subtitle: "All registered businesses on the platform.") do
          mode_segmented_control
        end
        stat_band
        status_tabs
        @view == "grid" ? merchants_grid_section : merchants_list_section
      end
    end

    private

    # ── Stat band ────────────────────────────────────────────────────────────────

    def stat_band
      render UI::Grid.new(columns: 4) do
        stat_cell("Active Merchants", @stats[:active].to_s,        sub: "Transacting on the platform")
        stat_cell("Pending KYB",      @stats[:pending_kyb].to_s,   sub: "Awaiting compliance verification")
        stat_cell("Suspended",        @stats[:suspended].to_s,     sub: @stats[:suspended].to_i.zero? ? "No suspended accounts" : "Restricted from live processing")
        stat_cell("Onboarded (30d)",  @stats[:onboarded_30d].to_s, sub: "New businesses in last 30 days")
      end
    end

    # ── Mode segmented pill toggle (header right) & Status tabs ─────────────────

    def mode_segmented_control
      base = { q: @query, status: @status, country: @country,
               from: @from, to: @to, view: @view }.reject { |_, v| v.blank? }
      render UI::ModeIndicator.new(
        active:   @mode.presence || "all",
        href_for: ->(val) { merchants_path(base.merge(mode: val)) }
      )
    end

    def status_tabs
      active_cnt  = @stats[:active].to_i
      pending_cnt = @stats[:pending_kyb].to_i
      susp_cnt    = @stats[:suspended].to_i

      base = { q: @query, country: @country, from: @from, to: @to,
               view: @view, mode: @mode }.reject { |_, v| v.blank? }
      render UI::Tabs.new do |t|
        t.tab "All",         href: merchants_path(base),                                   active: @status.blank?
        t.tab "Approved",    href: merchants_path(base.merge(status: "approved")),         active: @status == "approved",
                             count: active_cnt > 0 ? active_cnt : nil
        t.tab "Pending KYB", href: merchants_path(base.merge(status: "pending_kyb")),      active: @status == "pending_kyb",
                             count: pending_cnt > 0 ? pending_cnt : nil
        t.tab "Suspended",   href: merchants_path(base.merge(status: "suspended")),        active: @status == "suspended",
                             count: susp_cnt > 0 ? susp_cnt : nil
      end
    end

    # ── Toolbar (shared) ─────────────────────────────────────────────────────────

    def toolbar_content
      form(action: merchants_path, method: "get",
           data: { controller: "filter-form", filter_form_target: "form" }) do
        input(type: "hidden", name: "view",    value: @view)
        input(type: "hidden", name: "mode",    value: @mode)    if @mode.present? && @mode != "all"
        input(type: "hidden", name: "status",  value: @status)  if @status.present?
        input(type: "hidden", name: "country", value: @country) if @country.present?
        input(type: "hidden", name: "from",    value: @from)    if @from.present?
        input(type: "hidden", name: "to",      value: @to)      if @to.present?
        div(class: FILTER_SEARCH_WRAP) do
          span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
            render UI::Icon.new(:search, class: "w-full h-full")
          end
          input(type: "search", name: "q", value: @query,
                placeholder: "Search business name or code…",
                class: FILTER_SEARCH_INPUT)
        end
      end

      div(class: "flex items-center gap-2") do
        country_select
        export_link
        render UI::FilterPopover.new(
          action:       merchants_path,
          status:       @status,
          country:      @country,
          mode:         @mode,
          from:         @from,
          to:           @to,
          query:        @query,
          visible_keys: %w[date]
        )
        view_toggle
      end
    end

    def country_select
      form(action: merchants_path, method: "get",
           data: { controller: "filter-form", filter_form_target: "form" }) do
        input(type: "hidden", name: "view",   value: @view)
        input(type: "hidden", name: "mode",   value: @mode)   if @mode.present? && @mode != "all"
        input(type: "hidden", name: "status", value: @status) if @status.present?
        input(type: "hidden", name: "q",      value: @query)  if @query.present?
        input(type: "hidden", name: "from",   value: @from)   if @from.present?
        input(type: "hidden", name: "to",     value: @to)     if @to.present?
        select(name: "country",
               class: "#{FILTER_SELECT} h-8",
               data: { action: "change->filter-form#submit" }) do
          option(value: "",   selected: @country.blank?)       { plain "All countries" }
          option(value: "GH", selected: @country == "GH")     { plain "Ghana" }
          option(value: "NG", selected: @country == "NG")     { plain "Nigeria" }
          option(value: "KE", selected: @country == "KE")     { plain "Kenya" }
          option(value: "CI", selected: @country == "CI")     { plain "Côte d'Ivoire" }
        end
      end
    end

    def export_link
      export_params = { status: @status, country: @country, mode: @mode,
                        from: @from, to: @to, q: @query }.compact_blank
      a(href: new_merchants_export_path(export_params),
        class: "inline-flex items-center gap-[5px] px-3 h-8 border border-gray-200 rounded-[9px] " \
               "text-[12.5px] font-medium text-gray-600 bg-white cursor-pointer transition-colors " \
               "hover:border-gray-400 hover:text-gray-800 no-underline",
        data: { turbo_frame: "modal-frame" }) do
        render UI::Icon.new(:download, class: "w-3 h-3")
        plain "Export"
      end
    end

    def active_filter_chips
      chips    = []
      base_all = { status: @status, country: @country, mode: @mode,
                   q: @query, from: @from, to: @to }.compact_blank

      if @country.present?
        country_names = { "GH" => "Ghana", "NG" => "Nigeria", "KE" => "Kenya", "CI" => "Côte d'Ivoire" }
        chips << { label: "Country", value: country_names.fetch(@country, @country),
                   remove_path: merchants_path(base_all.except(:country)) }
      end

      if @from.present? || @to.present?
        chips << { label: "Date", value: [ @from, @to ].compact.join(" – "),
                   remove_path: merchants_path(base_all.except(:from, :to)) }
      end

      return if chips.empty?

      clear_base = base_all.except(:country, :from, :to)
      render UI::FilterActiveChips.new(chips: chips, clear_path: merchants_path(clear_base))
    end

    def view_toggle
      base = { q: @query, status: @status, country: @country,
               from: @from, to: @to, mode: @mode }.reject { |_, v| v.blank? }

      div(class: "flex items-center bg-gray-100 p-[3px] rounded-[10px] gap-[2px]") do
        [ [ :list, "list" ], [ :grid, "grid" ] ].each do |(icon_name, view_val)|
          active = @view == view_val
          attrs  = { href: merchants_path(base.merge(view: view_val)),
                     class: "flex items-center justify-center w-[30px] h-[30px] rounded-[8px] transition-all" }
          if active
            attrs[:class] += " bg-white text-gray-800"
            attrs[:style]  = "box-shadow:0 1px 3px rgba(0,0,0,0.10),0 1px 2px rgba(0,0,0,0.06)"
          else
            attrs[:class] += " text-gray-400 hover:text-gray-600"
          end
          a(**attrs) { render UI::Icon.new(icon_name, class: "w-[13px] h-[13px]") }
        end
      end
    end

    # ── Grid view ─────────────────────────────────────────────────────────────

    def merchants_grid_section
      div(class: "#{SURFACE_CARD} mb-4") do
        div(class: "flex items-center justify-between px-5 py-3.5") do
          toolbar_content
        end
        active_filter_chips
      end

      if @merchants.empty?
        div(class: "flex flex-col items-center justify-center text-center py-16") do
          div(class: "w-12 h-12 rounded-2xl icon-brand flex items-center justify-center mb-3") do
            span(class: "flex w-6 h-6") { render UI::Icon.new(:layers, class: "w-full h-full") }
          end
          p(class: "#{TYPE_BODY_MD} mb-1") { plain "No merchants found" }
          p(class: TYPE_CAPTION) { plain "Try a different search or filter." }
        end
      else
        div(class: "grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3") do
          @merchants.each { |m| merchant_grid_card(m) }
        end
        render UI::Pagination.new(pagy: @pagy, class: "mt-4") if @pagy && @pagy.pages > 1
      end
    end

    def merchant_grid_card(m)
      initials = m.legal_name&.split&.map { |w| w[0] }&.first(2)&.join&.upcase || "??"
      vol      = @mtd_volumes[m.merchant_code]
      vol_str  = (vol.nil? || vol == 0) ? "GHS 0.00" : format_money(vol)

      a(href: merchant_path(m),
        class: "group block #{SURFACE_CARD} p-5 no-underline #{CARD_HOVER}") do
        div(class: "flex items-start justify-between mb-4") do
          render UI::Avatar.new(initials, size: :lg)
          render UI::StatusBadge.new(status: m.status)
        end

        div(class: "mb-3") do
          p(class: "text-[13.5px] font-semibold text-gray-900 leading-tight tracking-[-0.01em]") do
            plain m.legal_name || "—"
          end
          p(class: "#{TYPE_CAPTION} mt-[3px]") { plain m.merchant_code || m.submitted_by_email || "—" }
        end

        div(class: "flex items-center justify-between mb-4") do
          div do
            p(class: "text-[10.5px] text-gray-400 font-medium uppercase tracking-wide") { plain "Volume (MTD)" }
            p(class: "text-[13px] font-semibold text-gray-800 tabular-nums mt-[2px]") { plain vol_str }
          end
          if m.country.present?
            span(class: "text-[11px] font-medium text-gray-500 bg-gray-100 px-2 py-[3px] rounded-lg") do
              plain m.country
            end
          end
        end

        div(class: "flex items-center justify-between pt-3 border-t border-gray-50") do
          p(class: TYPE_CAPTION) { plain "Applied #{fmt_date(m.last_applied_at)}" }
          span(class: "flex w-[13px] h-[13px] text-gray-300 flex-shrink-0 " \
                      "group-hover:text-gray-500 group-hover:translate-x-[2px] transition-all") do
            render UI::Icon.new(:chev_right, class: "w-full h-full")
          end
        end
      end
    end

    # ── List view ─────────────────────────────────────────────────────────────

    def merchants_list_section
      offset      = @pagy ? @pagy.offset : 0
      mtd_volumes = @mtd_volumes

      render UI::Datatable.new(records: @merchants, pagy: @pagy,
                               empty_message: "No merchants registered yet.") do |t|
        t.header { toolbar_content }
        t.sub_header { active_filter_chips }

        t.column("#", class: "text-gray-400 tabular-nums text-right w-8") do |_, i|
          plain((offset + i + 1).to_s)
        end

        t.column("Business") do |m|
          initials = m.legal_name&.split&.map { |w| w[0] }&.first(2)&.join&.upcase || "??"
          div(class: "flex items-center gap-[10px]") do
            render UI::Avatar.new(initials, size: :sm)
            div do
              p(class: TYPE_BODY_MD) { plain m.legal_name || "—" }
              p(class: TYPE_CAPTION) { plain m.submitted_by_email || "—" }
            end
          end
        end

        t.column("Code") { |m| span(class: TYPE_MONO) { plain m.merchant_code || "—" } }
        t.column("Country") { |m| span(class: TYPE_CAPTION) { plain m.country || "—" } }
        t.column("KYB Status") { |m| render UI::StatusBadge.new(status: m.status) }

        t.column("Volume (MTD)") do |m|
          minor_units = mtd_volumes[m.merchant_code]
          if minor_units.nil? || minor_units == 0
            span(class: TYPE_CAPTION) { plain m.merchant_code.present? ? "GHS 0.00" : "—" }
          else
            span(class: "text-[13px] font-semibold text-gray-800 tabular-nums") do
              plain format_money(minor_units)
            end
          end
        end

        t.column("Applied") do |m|
          span(class: TYPE_CAPTION) { plain fmt_date(m.last_applied_at) }
        end

        t.actions do |m|
          a(href: merchant_path(m), class: DROPDOWN_ITEM) do
            render UI::Icon.new(:eye, class: ICON_SM)
            plain "View"
          end
        end
      end
    end
  end
end
