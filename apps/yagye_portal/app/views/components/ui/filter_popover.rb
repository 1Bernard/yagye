# frozen_string_literal: true

module UI
  # Stripe-style attribute-first filter popover.
  # Replaces the drawer-based filter with a compact popover that shows:
  #   1. An attribute list (Status, Method, Provider, Date Range, Advanced*)
  #   2. A value-input panel after clicking an attribute
  #   3. An advanced VQB panel (ops only, when show_advanced: true)
  #
  # Each panel has its own mini-form that carries all currently-active filters
  # as hidden inputs, so applying one filter never clears others.
  #
  # Usage:
  #   render UI::FilterPopover.new(
  #     action:  payments_path,
  #     status:  @status_filter, method: @method_filter, provider: @provider_filter,
  #     from:    @from, to: @to, query: @query, mode: @mode_filter,
  #     vqb_conditions: @filters_conditions,
  #     show_advanced:  @show_merchant
  #   )
  class FilterPopover < ApplicationComponent
    include UI::Theme

    ATTRIBUTES = [
      { key: "status",   label: "Status",         icon: :check_circle },
      { key: "method",   label: "Payment Method",  icon: :credit_card  },
      { key: "provider", label: "Provider",        icon: :building     },
      { key: "date",     label: "Date Range",      icon: :calendar     },
      { key: "currency", label: "Currency",        icon: :globe        },
      { key: "amount",   label: "Amount",          icon: :hash         },
      { key: "risk",     label: "Risk flag",       icon: :flag         }
    ].freeze

    REASON_ATTRIBUTE = { key: "reason", label: "Reason", icon: :flag }.freeze

    REASON_OPTIONS = [
      [ "All reasons",          ""             ],
      [ "Fraud",                "fraud"        ],
      [ "Duplicate charge",     "duplicate"    ],
      [ "Product not received", "not_received" ],
      [ "Unrecognised",         "unrecognised" ],
      [ "Other",                "other"        ]
    ].freeze

    DATE_OPS = [
      ["is in the last",   "last"        ],
      ["is between",       "between"     ],
      ["is on or after",   "on_or_after" ],
      ["is before or on",  "before_or_on"]
    ].freeze

    RISK_OPTIONS = [
      ["Any",          ""       ],
      ["Allowed",      "allow"  ],
      ["Under review", "review" ],
      ["Flagged",      "block"  ]
    ].freeze

    DATE_UNITS = [["days", "days"], ["weeks", "weeks"], ["months", "months"]].freeze

    POPOVER_PANEL = "fixed z-50 w-[290px] bg-white border border-gray-100 rounded-xl shadow-xl " \
                    "transition-[opacity,transform] duration-150 overflow-hidden " \
                    "opacity-0 translate-y-1 scale-[0.98] pointer-events-none"

    def initialize(action: nil, base_path: nil, status: nil, method: nil, provider: nil,
                   from: nil, to: nil, date_op: nil, date_last_n: nil, date_last_unit: nil,
                   currency: nil, risk: nil, amount_min: nil, amount_max: nil,
                   query: nil, mode: nil, vqb_conditions: [], show_advanced: false,
                   merchant: false, saved_filters: [], namespace: "Payments",
                   reason: nil, visible_keys: nil, tab: nil, state: nil, severity: nil,
                   custom_attributes: [])
      @action           = action || base_path
      @status           = status
      @method           = method
      @provider         = provider
      @from             = from
      @to               = to
      @date_op          = date_op
      @date_last_n      = date_last_n
      @date_last_unit   = date_last_unit
      @currency         = currency
      @risk             = risk
      @amount_min       = amount_min
      @amount_max       = amount_max
      @query            = query
      @mode             = mode
      @vqb_conditions   = Array(vqb_conditions)
      @show_advanced    = show_advanced
      @merchant         = merchant
      @saved_filters    = Array(saved_filters)
      @namespace        = namespace
      @reason           = reason
      @visible_keys     = visible_keys
      @tab              = tab
      @state            = state
      @severity         = severity
      @custom_attributes = Array(custom_attributes)
    end

    def view_template
      count = active_filter_count

      div(class: "relative", data: { controller: "filter-popover" }) do
        trigger_button(count)

        div(class: POPOVER_PANEL, data: { filter_popover_target: "panel" }) do
          popover_header
          attribute_list_panel
          value_panel("status",   "Status")          { status_input   } if show_attr?("status")
          value_panel("method",   "Payment Method")  { method_input   } if show_attr?("method")
          value_panel("provider", "Provider")        { provider_input } if show_attr?("provider")
          value_panel("date",     "Date Range")      { date_input     } if show_attr?("date")
          value_panel("currency", "Currency")        { currency_input } if show_attr?("currency")
          value_panel("amount",   "Amount")          { amount_input   } if show_attr?("amount")
          value_panel("risk",     "Risk flag")       { risk_input     } if show_attr?("risk") && !@merchant
          value_panel("reason",   "Reason")          { reason_input   } if show_attr?("reason")
          @custom_attributes.each do |attr|
            value_panel(attr[:key], attr[:label]) { custom_input(attr) }
          end
          advanced_panel if @show_advanced
          save_panel     if active_filter_count > 0 && @visible_keys.nil?
        end
      end
    end

    private

    # ── Trigger ────────────────────────────────────────────────────────────────

    def trigger_button(count)
      active = count > 0
      button(type: "button",
             class: "inline-flex items-center gap-[5px] px-3 h-8 border rounded-[9px] " \
                    "text-[12.5px] font-medium bg-white cursor-pointer transition-colors " \
                    "#{active ? 'border-gray-400 text-gray-900' : 'border-gray-200 text-gray-600'} " \
                    "hover:border-gray-400",
             data: { action: "click->filter-popover#toggle" }) do
        render UI::Icon.new(:filter, class: "w-3 h-3")
        plain "Filters"
        if active
          span(class: "ml-[2px] inline-flex items-center justify-center w-4 h-4 rounded-full " \
                      "text-white text-[9px] font-bold leading-none",
               style: "background:#{BRAND}") { plain count.to_s }
        end
      end
    end

    def active_filter_count
      standard = [
        @status.present?,
        @method.present?,
        @provider.present?,
        date_active?,
        @currency.present?,
        @risk.present?,
        (@amount_min.present? || @amount_max.present?),
        @reason.present?,
        @vqb_conditions.any? { |c| c["field"].present? || c[:field].present? }
      ].count(true)
      standard + @custom_attributes.count { |a| a[:value].present? }
    end

    def date_active?
      @date_op == "last" ? @date_last_n.present? : (@from.present? || @to.present?)
    end

    # ── Popover header ─────────────────────────────────────────────────────────

    def popover_header
      div(class: "flex items-center justify-between px-4 py-3 border-b border-gray-100") do
        p(class: TYPE_BODY_MD) { plain "Filter by" }
        button(type: "button",
               class: BTN_ICON,
               data: { action: "click->filter-popover#close" }) do
          span(class: "flex w-[10px] h-[10px]") { render UI::Icon.new(:x, class: "w-full h-full") }
        end
      end
    end

    # ── Attribute list panel ───────────────────────────────────────────────────

    def attribute_list_panel
      div(data: { filter_popover_target: "attributeList" }) do
        div(class: "px-3 pt-3 pb-2") do
          div(class: "flex items-center gap-2 px-3 h-8 border border-gray-200 rounded-[8px] bg-gray-50") do
            span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
              render UI::Icon.new(:search, class: "w-full h-full")
            end
            input(type: "search",
                  placeholder: "Search filters…",
                  class: "border-0 outline-none bg-transparent text-[12.5px] text-gray-700 " \
                         "flex-1 min-w-0 placeholder:text-gray-400",
                  data: { filter_popover_target: "searchInput",
                          action: "input->filter-popover#searchAttributes" })
          end
        end

        div(class: "px-2 pb-2") do
          visible_attributes = compute_visible_attributes
          visible_attributes.each { |attr| attribute_row(attr) }

          if active_filter_count > 0 && @visible_keys.nil?
            div(class: "h-px bg-gray-100 my-1.5 mx-1")
            button(type: "button",
                   class: "#{DROPDOWN_ITEM} justify-between group text-indigo-500 hover:bg-indigo-50",
                   data: { filter_popover_target: "attributeItem",
                           action: "click->filter-popover#selectAttribute",
                           attribute: "save" }) do
              span(class: "flex items-center gap-2.5") do
                span(class: "flex w-[13px] h-[13px]") do
                  render UI::Icon.new(:bookmark, class: "w-full h-full")
                end
                plain "Save this view"
              end
              span(class: "flex w-3 h-3 opacity-30") do
                render UI::Icon.new(:chev_right, class: "w-full h-full")
              end
            end
          end

          if @show_advanced
            div(class: "h-px bg-gray-100 my-1.5 mx-1")
            button(type: "button",
                   class: "#{DROPDOWN_ITEM} justify-between group",
                   style: "color:#3D47F5",
                   data: { filter_popover_target: "attributeItem",
                           action: "click->filter-popover#selectAttribute",
                           attribute: "advanced" }) do
              span(class: "flex items-center gap-2.5") do
                span(class: "flex w-[13px] h-[13px]") do
                  render UI::Icon.new(:settings, class: "w-full h-full")
                end
                plain "Advanced conditions"
              end
              span(class: "flex w-3 h-3 opacity-30") do
                render UI::Icon.new(:chev_right, class: "w-full h-full")
              end
            end
          end

        end
      end
    end

    def attribute_row(attr)
      active = attribute_active?(attr[:key])
      button(type: "button",
             class: "#{DROPDOWN_ITEM} justify-between",
             data: { filter_popover_target: "attributeItem",
                     action: "click->filter-popover#selectAttribute",
                     attribute: attr[:key] }) do
        span(class: "flex items-center gap-2.5") do
          span(class: "flex w-[13px] h-[13px] #{active ? 'text-[#3D47F5]' : 'text-gray-400'}") do
            render UI::Icon.new(attr[:icon], class: "w-full h-full")
          end
          span(class: active ? "font-medium text-gray-900" : "") { plain attr[:label] }
        end
        span(class: "flex items-center gap-1.5") do
          if active
            span(class: "w-1.5 h-1.5 rounded-full flex-shrink-0",
                 style: "background:#{BRAND}")
          end
          span(class: "flex w-3 h-3 text-gray-300") do
            render UI::Icon.new(:chev_right, class: "w-full h-full")
          end
        end
      end
    end

    def attribute_active?(key)
      case key
      when "status"   then @status.present?
      when "method"   then @method.present?
      when "provider" then @provider.present?
      when "date"     then date_active?
      when "currency" then @currency.present?
      when "risk"     then @risk.present?
      when "amount"   then @amount_min.present? || @amount_max.present?
      when "reason"   then @reason.present?
      else
        @custom_attributes.find { |a| a[:key] == key }&.fetch(:value, nil).present?
      end
    end

    def compute_visible_attributes
      standard = if @visible_keys
        all = ATTRIBUTES + [REASON_ATTRIBUTE]
        all.select { |a| @visible_keys.include?(a[:key]) }
      elsif @merchant
        ATTRIBUTES.reject { |a| a[:key] == "risk" }
      else
        ATTRIBUTES
      end
      standard + @custom_attributes
    end

    def show_attr?(key)
      @visible_keys.nil? || @visible_keys.include?(key)
    end

    # ── Value panels ───────────────────────────────────────────────────────────

    def value_panel(attr_key, label, &block)
      div(class: "hidden",
          data: { filter_popover_target: "valuePanel", attr: attr_key }) do
        div(class: "flex items-center gap-2 px-4 py-3 border-b border-gray-100") do
          button(type: "button",
                 class: BTN_ICON,
                 data: { action: "click->filter-popover#back" }) do
            span(class: "flex w-[10px] h-[10px]") do
              render UI::Icon.new(:chev_left, class: "w-full h-full")
            end
          end
          p(class: TYPE_BODY_MD) { plain label }
        end

        form(action: @action, method: "get", class: "px-4 py-3 space-y-3") do
          base_hidden_params(except: attr_key)
          yield
          div(class: "flex justify-end pt-1") do
            button(type: "submit", class: BTN_PRIMARY) { plain "Apply" }
          end
        end
      end
    end

    # ── Specific filter inputs ─────────────────────────────────────────────────

    def status_input
      select(name: "status", class: "#{FILTER_SELECT} w-full h-9") do
        Payments::FilterView::STATUSES.each do |label, val|
          option(value: val, selected: val == @status.to_s) { plain label }
        end
      end
    end

    def method_input
      select(name: "method", class: "#{FILTER_SELECT} w-full h-9") do
        Payments::FilterView::METHODS.each do |label, val, *|
          option(value: val, selected: val == @method.to_s) { plain label }
        end
      end
    end

    def provider_input
      select(name: "provider", class: "#{FILTER_SELECT} w-full h-9") do
        Payments::FilterView::PROVIDERS.each do |label, val|
          option(value: val, selected: val == @provider.to_s) { plain label }
        end
      end
    end

    def date_input
      effective_op = @date_op.presence || "between"
      div(class: "space-y-3") do
        select(name: "date_op",
               class: "#{FILTER_SELECT} w-full h-9",
               data: { action: "change->filter-popover#changeDateOp" }) do
          DATE_OPS.each do |label, val|
            option(value: val, selected: val == effective_op) { plain label }
          end
        end

        # "is in the last N unit" section
        div(class: effective_op == "last" ? "" : "hidden",
            data: { filter_popover_target: "dateOpSection", for_op: "last" }) do
          div(class: "flex items-center gap-2") do
            span(class: "text-[12px] text-gray-400 flex-shrink-0") { plain "→" }
            input(type: "number", name: "date_last_n", value: @date_last_n,
                  min: "1", placeholder: "7",
                  disabled: effective_op != "last",
                  class: "#{FILTER_DATE} h-9 w-20 text-center")
            select(name: "date_last_unit",
                   disabled: effective_op != "last",
                   class: "#{FILTER_SELECT} h-9 flex-1") do
              DATE_UNITS.each do |label, val|
                option(value: val, selected: (val == (@date_last_unit.presence || "days"))) { plain label }
              end
            end
          end
        end

        # "is between" section
        div(class: effective_op == "between" ? "" : "hidden",
            data: { filter_popover_target: "dateOpSection", for_op: "between" }) do
          div do
            label(class: TYPE_MICRO + " mb-1 block") { plain "From" }
            input(type: "date", name: "from", value: @from,
                  disabled: effective_op != "between",
                  class: "#{FILTER_DATE} w-full h-9")
          end
          div(class: "mt-2") do
            label(class: TYPE_MICRO + " mb-1 block") { plain "To" }
            input(type: "date", name: "to", value: @to,
                  disabled: effective_op != "between",
                  class: "#{FILTER_DATE} w-full h-9")
          end
        end

        # "is on or after" section
        div(class: effective_op == "on_or_after" ? "" : "hidden",
            data: { filter_popover_target: "dateOpSection", for_op: "on_or_after" }) do
          label(class: TYPE_MICRO + " mb-1 block") { plain "Date" }
          input(type: "date", name: "from", value: @from,
                disabled: effective_op != "on_or_after",
                class: "#{FILTER_DATE} w-full h-9")
        end

        # "is before or on" section
        div(class: effective_op == "before_or_on" ? "" : "hidden",
            data: { filter_popover_target: "dateOpSection", for_op: "before_or_on" }) do
          label(class: TYPE_MICRO + " mb-1 block") { plain "Date" }
          input(type: "date", name: "to", value: @to,
                disabled: effective_op != "before_or_on",
                class: "#{FILTER_DATE} w-full h-9")
        end
      end
    end

    def currency_input
      select(name: "currency", class: "#{FILTER_SELECT} w-full h-9") do
        Payments::FilterView::CURRENCIES.each do |label, val|
          option(value: val, selected: val == @currency.to_s) { plain label }
        end
      end
    end

    def amount_input
      div(class: "space-y-2") do
        div do
          label(class: TYPE_MICRO + " mb-1 block") { plain "Min amount" }
          div(class: "relative") do
            input(type: "number", name: "amount_min", value: @amount_min,
                  min: "0", step: "0.01", placeholder: "0.00",
                  class: "#{FILTER_DATE} w-full h-9 pl-9")
            span(class: "absolute left-3 top-1/2 -translate-y-1/2 text-[11.5px] text-gray-400 pointer-events-none") do
              plain @currency.presence || "GHS"
            end
          end
        end
        div do
          label(class: TYPE_MICRO + " mb-1 block") { plain "Max amount" }
          div(class: "relative") do
            input(type: "number", name: "amount_max", value: @amount_max,
                  min: "0", step: "0.01", placeholder: "0.00",
                  class: "#{FILTER_DATE} w-full h-9 pl-9")
            span(class: "absolute left-3 top-1/2 -translate-y-1/2 text-[11.5px] text-gray-400 pointer-events-none") do
              plain @currency.presence || "GHS"
            end
          end
        end
      end
    end

    def risk_input
      select(name: "risk", class: "#{FILTER_SELECT} w-full h-9") do
        RISK_OPTIONS.each do |label, val|
          option(value: val, selected: val == @risk.to_s) { plain label }
        end
      end
    end

    def reason_input
      select(name: "reason", class: "#{FILTER_SELECT} w-full h-9") do
        REASON_OPTIONS.each do |label, val|
          option(value: val, selected: val == @reason.to_s) { plain label }
        end
      end
    end

    def custom_input(attr)
      select(name: (attr[:param] || attr[:key]).to_s, class: "#{FILTER_SELECT} w-full h-9") do
        attr[:options].each do |opt_label, opt_val|
          option(value: opt_val.to_s, selected: opt_val.to_s == attr[:value].to_s) { plain opt_label }
        end
      end
    end

    # ── Advanced (VQB) panel ───────────────────────────────────────────────────

    def advanced_panel
      div(class: "hidden",
          data: { filter_popover_target: "advancedPanel" }) do
        div(class: "flex items-center gap-2 px-4 py-3 border-b border-gray-100") do
          button(type: "button",
                 class: BTN_ICON,
                 data: { action: "click->filter-popover#back" }) do
            span(class: "flex w-[10px] h-[10px]") do
              render UI::Icon.new(:chev_left, class: "w-full h-full")
            end
          end
          p(class: TYPE_BODY_MD) { plain "Advanced conditions" }
        end

        div(class: "px-4 py-4 space-y-3 max-h-[320px] overflow-y-auto") do
          form(action: @action, method: "get", class: "space-y-3") do
            base_hidden_params(except: "advanced")
            render UI::QueryBuilder.new(conditions: @vqb_conditions, merchant: @merchant)
            div(class: "flex justify-end pt-2") do
              button(type: "submit", class: BTN_PRIMARY) { plain "Apply" }
            end
          end
        end
      end
    end

    # ── Save panel ────────────────────────────────────────────────────────────

    def save_panel
      div(class: "hidden",
          data: { filter_popover_target: "savePanel" }) do
        div(class: "flex items-center gap-2 px-4 py-3 border-b border-gray-100") do
          button(type: "button",
                 class: BTN_ICON,
                 data: { action: "click->filter-popover#back" }) do
            span(class: "flex w-[10px] h-[10px]") do
              render UI::Icon.new(:chev_left, class: "w-full h-full")
            end
          end
          p(class: TYPE_BODY_MD) { plain "Save this view" }
        end

        div(class: "px-4 py-4") do
          form(action: settings_saved_filters_path, method: "post", class: "space-y-3") do
            input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
            input(type: "hidden", name: "saved_filter[namespace]", value: @namespace)
            save_filter_hidden_params
            input(type: "text",
                  name: "saved_filter[name]",
                  placeholder: "Name this view…",
                  required: true,
                  class: "#{FILTER_SELECT} w-full h-9")
            div(class: "flex items-center gap-2 text-[12px] text-gray-600") do
              input(type: "checkbox", id: "sf_shared", name: "saved_filter[shared_with_merchant]",
                    value: "1", class: "rounded border-gray-300")
              label(for: "sf_shared") { plain "Share with teammates" }
            end
            button(type: "submit", class: "#{BTN_PRIMARY} w-full justify-center") do
              plain "Save view"
            end
          end
        end
      end
    end

    def save_filter_hidden_params
      input(type: "hidden", name: "saved_filter[filters][status]",        value: @status)        if @status.present?
      input(type: "hidden", name: "saved_filter[filters][method]",        value: @method)        if @method.present?
      input(type: "hidden", name: "saved_filter[filters][provider]",      value: @provider)      if @provider.present?
      input(type: "hidden", name: "saved_filter[filters][currency]",      value: @currency)      if @currency.present?
      input(type: "hidden", name: "saved_filter[filters][risk]",          value: @risk)          if @risk.present?
      input(type: "hidden", name: "saved_filter[filters][amount_min]",    value: @amount_min)    if @amount_min.present?
      input(type: "hidden", name: "saved_filter[filters][amount_max]",    value: @amount_max)    if @amount_max.present?
      input(type: "hidden", name: "saved_filter[filters][date_op]",       value: @date_op)       if @date_op.present?
      input(type: "hidden", name: "saved_filter[filters][date_last_n]",   value: @date_last_n)   if @date_last_n.present?
      input(type: "hidden", name: "saved_filter[filters][date_last_unit]",value: @date_last_unit) if @date_last_unit.present?
      input(type: "hidden", name: "saved_filter[filters][from]",          value: @from)          if @from.present?
      input(type: "hidden", name: "saved_filter[filters][to]",            value: @to)            if @to.present?
      @vqb_conditions.each_with_index do |cond, i|
        next if cond["field"].blank? && cond[:field].blank?
        field = cond["field"] || cond[:field]
        op    = cond["op"]    || cond[:op]
        value = cond["value"] || cond[:value]
        input(type: "hidden", name: "saved_filter[filters][filters][#{i}][field]", value: field)
        input(type: "hidden", name: "saved_filter[filters][filters][#{i}][op]",    value: op)
        input(type: "hidden", name: "saved_filter[filters][filters][#{i}][value]", value: value)
      end
    end

    # ── Hidden params helpers ──────────────────────────────────────────────────

    def base_hidden_params(except:)
      input(type: "hidden", name: "q",          value: @query)      if @query.present?
      input(type: "hidden", name: "tab",         value: @tab)        if @tab.present?
      input(type: "hidden", name: "state",       value: @state)      if @state.present?
      input(type: "hidden", name: "mode",        value: @mode)       if @mode.present?
      input(type: "hidden", name: "status",      value: @status)     if @status.present?    && except != "status"
      input(type: "hidden", name: "method",      value: @method)     if @method.present?    && except != "method"
      input(type: "hidden", name: "provider",    value: @provider)   if @provider.present?  && except != "provider"
      input(type: "hidden", name: "currency",    value: @currency)   if @currency.present?  && except != "currency"
      input(type: "hidden", name: "risk",        value: @risk)       if @risk.present?      && except != "risk"
      input(type: "hidden", name: "amount_min",  value: @amount_min) if @amount_min.present? && except != "amount"
      input(type: "hidden", name: "amount_max",  value: @amount_max) if @amount_max.present? && except != "amount"
      input(type: "hidden", name: "reason",       value: @reason)     if @reason.present?    && except != "reason"
      input(type: "hidden", name: "severity",    value: @severity)   if @severity.present?  && except != "severity"

      unless except == "date"
        input(type: "hidden", name: "date_op",        value: @date_op)        if @date_op.present?
        input(type: "hidden", name: "date_last_n",    value: @date_last_n)    if @date_last_n.present?
        input(type: "hidden", name: "date_last_unit", value: @date_last_unit) if @date_last_unit.present?
        input(type: "hidden", name: "from",           value: @from)           if @from.present?
        input(type: "hidden", name: "to",             value: @to)             if @to.present?
      end

      @custom_attributes.each do |attr|
        param = (attr[:param] || attr[:key]).to_s
        next if attr[:value].blank? || except == attr[:key]
        input(type: "hidden", name: param, value: attr[:value].to_s)
      end

      return if except == "advanced"

      @vqb_conditions.each_with_index do |cond, i|
        next if cond["field"].blank? && cond[:field].blank?
        field = cond["field"] || cond[:field]
        op    = cond["op"]    || cond[:op]
        value = cond["value"] || cond[:value]
        input(type: "hidden", name: "filters[#{i}][field]", value: field)
        input(type: "hidden", name: "filters[#{i}][op]",    value: op)
        input(type: "hidden", name: "filters[#{i}][value]", value: value)
      end
    end
  end
end
