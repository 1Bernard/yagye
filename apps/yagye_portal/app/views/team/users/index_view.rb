# frozen_string_literal: true

module Team
  module Users
    class IndexView < ApplicationComponent
      include UI::Theme

      def initialize(users: [], can_invite: false, query: nil, role: nil, status: nil, view: "list")
        @users      = users
        @can_invite = can_invite
        @query      = query
        @role       = role
        @status     = status
        @view       = view
      end

      def view_template
        render Layout::Shell.new(
          active_nav: :team_users,
          title:      "Team members",
          breadcrumbs: [ { label: "Users" } ]
        ) do
          render UI::PageHeader.new(title: "Team members", subtitle: "Manage who has access to your account.") do
            render UI::Button.new(variant: :secondary, href: team_activity_log_path) do
              render UI::Icon.new(:clock, class: ICON_SM)
              plain "Activity log"
            end
            if @can_invite
              render UI::Button.new(variant: :primary, href: new_team_user_path,
                                    data: { turbo_frame: "drawer-frame" }) do
                render UI::Icon.new(:plus, class: ICON_SM)
                plain "Invite member"
              end
            end
          end
          team_tab_bar
          @view == "grid" ? users_grid_section : users_list_section
        end
      end

      private

      # ── Section tab bar ───────────────────────────────────────────────────────

      def team_tab_bar
        render UI::Tabs.new do |t|
          t.tab "Members",             href: team_users_path, active: true
          t.tab "Roles & permissions", href: team_roles_path, active: false
        end
      end

      # ── Toolbar (shared between list + grid) ──────────────────────────────────

      ROLE_OPTIONS = [
        ["All roles",          ""],
        ["Merchant Owner",     "merchant_owner"],
        ["Finance",            "merchant_finance"],
        ["Developer",          "merchant_developer"],
        ["Support",            "merchant_support"],
        ["Ops Analyst",        "ops_analyst"],
        ["Ops Manager",        "ops_manager"],
        ["Compliance Analyst", "compliance_analyst"],
        ["Compliance Manager", "compliance_manager"]
      ].freeze

      def toolbar_content
        return unless show_toolbar_controls?

        form(action: team_users_path, method: "get",
             data: { controller: "filter-form", filter_form_target: "form" }) do
          div(class: FILTER_SEARCH_WRAP) do
            span(class: "flex w-[13px] h-[13px] text-gray-400 flex-shrink-0") do
              render UI::Icon.new(:search, class: "w-full h-full")
            end
            input(type: "search", name: "q", value: @query,
                  placeholder: "Search by name or email…",
                  class: FILTER_SEARCH_INPUT)
          end
        end

        div(class: "flex items-center gap-2") do
          render UI::FilterPopover.new(
            action:            team_users_path,
            query:             @query,
            visible_keys:      [],
            custom_attributes: [
              {
                key:     "role",
                label:   "Role",
                icon:    :user,
                value:   @role,
                options: ROLE_OPTIONS
              }
            ]
          )
          a(href: new_team_users_export_path(role: @role, q: @query),
            class: "inline-flex items-center gap-[5px] px-3 h-8 border border-gray-200 rounded-[9px] " \
                   "text-[12.5px] font-medium text-gray-600 bg-white cursor-pointer transition-colors " \
                   "hover:border-gray-400 hover:text-gray-800 no-underline",
            data: { turbo_frame: "modal-frame" }) do
            render UI::Icon.new(:download, class: "w-3 h-3")
            plain "Export"
          end
          view_toggle
        end
      end

      def active_filter_chips
        chips    = []
        base_all = { q: @query, role: @role }.compact_blank
        if @role.present?
          label = ROLE_OPTIONS.find { |_, v| v == @role }&.first || @role.humanize
          chips << { label: "Role", value: label,
                     remove_path: team_users_path(base_all.except(:role)) }
        end
        return if chips.empty?
        render UI::FilterActiveChips.new(chips: chips, clear_path: team_users_path(base_all.except(:role)))
      end

      def view_toggle
        base = { q: @query, role: @role }.reject { |_, v| v.blank? }

        div(class: "flex items-center bg-gray-100 p-[3px] rounded-[10px] gap-[2px]") do
          [ [ :list, "list" ], [ :grid, "grid" ] ].each do |(icon_name, view_val)|
            active = @view == view_val
            attrs  = { href: team_users_path(base.merge(view: view_val)),
                       class: "flex items-center justify-center w-[30px] h-[30px] rounded-[8px] transition-all" }
            if active
              attrs[:class] += " bg-white text-gray-800"
              attrs[:style] = "box-shadow:0 1px 3px rgba(0,0,0,0.10),0 1px 2px rgba(0,0,0,0.06)"
            else
              attrs[:class] += " text-gray-400 hover:text-gray-600"
            end
            a(**attrs) { render UI::Icon.new(icon_name, class: "w-[13px] h-[13px]") }
          end
        end
      end

      # ── Grid view ─────────────────────────────────────────────────────────────

      def users_grid_section
        div(class: "bg-white border border-gray-100 rounded-2xl mb-4") do
          div(class: "flex items-center justify-between px-5 py-3.5") do
            toolbar_content
          end
          active_filter_chips
        end

        if @users.empty?
          div(class: "flex flex-col items-center justify-center text-center py-16") do
            div(class: "w-12 h-12 rounded-2xl icon-brand flex items-center justify-center mb-3") do
              span(class: "flex w-6 h-6") { render UI::Icon.new(:users, class: "w-full h-full") }
            end
            p(class: "#{TYPE_BODY_MD} mb-1") { plain "No team members found" }
            p(class: TYPE_CAPTION) { plain "Invite someone to get started." }
          end
        else
          div(class: "grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3") do
            @users.each { |u| user_grid_card(u) }
          end
        end
      end

      def user_grid_card(u)
        initials_str = u.full_name.split.map { |w| w[0] }.first(2).join.upcase
        roles        = u.roles

        a(href: team_user_path(u),
          class: "group block bg-white border border-gray-100 rounded-2xl p-5 no-underline #{CARD_HOVER}") do
          div(class: "mb-4") { render UI::Avatar.new(initials_str, size: :lg) }

          div(class: "mb-3") do
            p(class: "text-[13.5px] font-semibold text-gray-900 leading-tight tracking-[-0.01em]") do
              plain u.full_name
            end
            p(class: "#{TYPE_CAPTION} mt-[3px]") { plain u.email }
          end

          div(class: "flex flex-wrap gap-1.5 min-h-[22px]") do
            if roles.empty?
              span(class: TYPE_CAPTION) { plain "No role" }
            else
              roles.first(2).each do |r|
                badge = r.scope == "internal" ? STATUS_INFO : STATUS_NEUTRAL
                span(class: "#{badge} #{BADGE}") { plain r.name }
              end
              if roles.size > 2
                span(class: "text-[10.5px] text-gray-400 font-medium") { plain "+#{roles.size - 2}" }
              end
            end
          end

          div(class: "flex items-center justify-between mt-4 pt-3 border-t border-gray-50") do
            p(class: TYPE_CAPTION) { plain "Joined #{fmt_date(u.created_at)}" }
            span(class: "flex w-[13px] h-[13px] text-gray-300 flex-shrink-0 " \
                        "group-hover:text-gray-500 group-hover:translate-x-[2px] transition-all") do
              render UI::Icon.new(:chev_right, class: "w-full h-full")
            end
          end
        end
      end

      # ── List view ─────────────────────────────────────────────────────────────

      def users_list_section
        can_invite = @can_invite

        render UI::Datatable.new(records: @users,
                                 empty_message: "No team members found. Invite someone to get started.") do |t|
          t.header { toolbar_content }
          t.sub_header { active_filter_chips }

          t.column("Member") do |u|
            is = u.full_name.split.map { |w| w[0] }.first(2).join.upcase
            div(class: "flex items-center gap-[10px]") do
              render UI::Avatar.new(is, size: :sm)
              div do
                p(class: TYPE_BODY_MD) { plain u.full_name }
                p(class: TYPE_CAPTION) { plain u.email }
              end
            end
          end

          t.column("Role") do |u|
            roles = u.roles
            if roles.empty?
              span(class: TYPE_CAPTION) { plain "No role" }
            else
              div(class: "flex flex-wrap gap-1") do
                roles.first(2).each do |r|
                  badge = r.scope == "internal" ? STATUS_INFO : STATUS_NEUTRAL
                  span(class: "#{badge} #{BADGE}") { plain r.name }
                end
                span(class: "text-[11px] text-gray-400") { plain "+#{roles.size - 2}" } if roles.size > 2
              end
            end
          end

          t.column("Type") do |u|
            if u.kind == "internal_staff"
              span(class: "#{STATUS_INFO} #{BADGE}") { plain "Staff" }
            else
              span(class: "#{STATUS_NEUTRAL} #{BADGE}") { plain "Merchant" }
            end
          end

          t.column("Last active") do |u|
            ts = u.last_sign_in_at
            span(class: TYPE_CAPTION) { plain(ts ? fmt_date(ts) : "Never") }
          end

          t.column("Joined") do |u|
            span(class: TYPE_CAPTION) { plain fmt_date(u.created_at) }
          end

          t.actions do |u|
            a(href: team_user_path(u), class: DROPDOWN_ITEM) do
              render UI::Icon.new(:eye, class: ICON_SM)
              plain "View profile"
            end
            if can_invite
              div(class: DROPDOWN_SEP)
              a(href: suspend_modal_team_user_path(u),
                class: DROPDOWN_ITEM_DANGER,
                data: { turbo_frame: "modal-frame" }) do
                render UI::Icon.new(:archive, class: ICON_SM)
                plain "Suspend"
              end
            end
          end
        end
      end

      def show_toolbar_controls?
        filters_active? || @users.any?
      end

      def filters_active?
        [@query, @role].any?(&:present?)
      end
    end
  end
end

