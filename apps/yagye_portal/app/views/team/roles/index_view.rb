# frozen_string_literal: true

module Team
  module Roles
    class IndexView < ApplicationComponent
      include UI::Theme

      SCOPE_ICON   = { "merchant" => :building, "internal" => :users }.freeze
      SCOPE_COLOR  = { "merchant" => "icon-green", "internal" => "icon-purple" }.freeze
      SCOPE_STATUS = { "merchant" => STATUS_SUCCESS, "internal" => STATUS_INTERNAL }.freeze
      SCOPE_PIP    = { "merchant" => "#16a34a", "internal" => "#7c3aed" }.freeze

      DOMAIN_LABELS = {
        "account"          => "Account",
        "developers"       => "Developers",
        "disputes"         => "Disputes",
        "kyb"              => "KYB",
        "merchants"        => "Merchants",
        "payments"         => "Payments",
        "payouts"          => "Payouts",
        "platform_finance" => "Platform Finance",
        "refunds"          => "Refunds",
        "reserves"         => "Reserves",
        "risk"             => "Risk",
        "settlements"      => "Settlements",
        "team"             => "Team"
      }.freeze

      GROUP_ICONS = {
        "account"          => :building,
        "developers"       => :hash,
        "disputes"         => :flag,
        "kyb"              => :shield,
        "merchants"        => :building,
        "payments"         => :credit_card,
        "payouts"          => :paper_plane,
        "platform_finance" => :bar_chart,
        "refunds"          => :rotate_ccw,
        "reserves"         => :lock,
        "risk"             => :alert_triangle,
        "settlements"      => :layers,
        "team"             => :users
      }.freeze

      def initialize(roles: [], can_manage: false)
        @roles      = roles
        @can_manage = can_manage
      end

      def view_template
        render Layout::Shell.new(
          active_nav: :team_users,
          title:      "Roles & Permissions",
          breadcrumbs: [ { label: "Roles & Permissions" } ]
        ) do
          render UI::PageHeader.new(
            title:    "Roles & permissions",
            subtitle: "Define what each team member can see and do."
          ) do
            if @can_manage
              render UI::Button.new(variant: :primary, href: new_team_role_path,
                                   data: { turbo_frame: "drawer-frame" }) do
                render UI::Icon.new(:plus, class: ICON_SM)
                plain "New role"
              end
            end
          end

          team_tab_bar
          div(class: "flex flex-col gap-5") do
            roles_section
            matrix_card
          end
        end
      end

      private

      # ── Section tab bar ───────────────────────────────────────────────────────

      def team_tab_bar
        render UI::Tabs.new do |t|
          t.tab "Members",             href: team_users_path, active: false
          t.tab "Roles & permissions", href: team_roles_path, active: true
        end
      end

      # ── Role sections ──────────────────────────────────────────────────────────

      def roles_section
        merchant_roles = @roles.select { |r| r.scope == "merchant" }
        internal_roles = @roles.select { |r| r.scope == "internal" }

        div(class: "flex flex-col gap-4") do
          scope_section("Merchant roles",    merchant_roles, "merchant")
          scope_section("Yagye staff roles", internal_roles, "internal") if internal_roles.any?
        end
      end

      def scope_section(title, roles, scope)
        icon_name  = SCOPE_ICON.fetch(scope, :key)
        color_cls  = SCOPE_COLOR.fetch(scope, "icon-brand")
        badge_cls  = SCOPE_STATUS.fetch(scope, STATUS_NEUTRAL)

        div(class: "bg-white border border-gray-100 rounded-2xl overflow-hidden") do
          div(class: "flex items-center justify-between px-6 py-4 border-b border-gray-100") do
            div(class: "flex items-center gap-3") do
              div(class: "w-8 h-8 rounded-lg #{color_cls} flex items-center justify-center flex-shrink-0") do
                span(class: "flex w-[14px] h-[14px]") { render UI::Icon.new(icon_name, class: "w-full h-full") }
              end
              p(class: "text-[14px] font-semibold text-gray-900") { plain title }
            end
            span(class: "#{BADGE} #{badge_cls}") do
              plain "#{roles.size} role#{roles.size == 1 ? '' : 's'}"
            end
          end

          if roles.empty?
            div(class: "px-6 py-10 text-center") do
              p(class: TYPE_CAPTION) { plain "No roles defined yet." }
            end
          else
            div(class: "divide-rows") do
              roles.each { |r| role_row(r, color_cls, scope) }
            end
          end
        end
      end

      def role_row(role, color_cls, scope)
        user_count = role.user_roles.size
        perm_count = role.permissions.size
        deletable  = @can_manage && !role.system_role? && user_count.zero?
        domains    = role_domain_chips(role)

        div(class: "flex items-center gap-4 px-6 py-[13px] hover:bg-gray-50/50 transition-colors") do
          div(class: "w-9 h-9 rounded-xl #{color_cls} flex items-center justify-center flex-shrink-0") do
            span(class: "flex w-[14px] h-[14px]") { render UI::Icon.new(:key, class: "w-full h-full") }
          end

          div(class: "flex-1 min-w-0") do
            div(class: "flex items-center gap-[7px] mb-[3px]") do
              p(class: "text-[13px] font-semibold text-gray-900") { plain role.name }
              if role.system_role?
                span(class: "#{BADGE_XS} #{STATUS_INFO}") { plain "System" }
              end
            end
            p(class: "text-[12px] text-gray-400 truncate leading-snug mb-[7px]") do
              plain role.description.to_s
            end
            unless domains.empty?
              div(class: "flex flex-wrap gap-[4px]") do
                domains.each do |chip|
                  span(style: "display:inline-flex;align-items:center;font-size:10.5px;font-weight:500;" \
                              "padding:2px 7px;border-radius:5px;background:#{SURFACE};color:#{MUTED_TEXT};" \
                              "border:1px solid #{BORDER}") do
                    plain chip
                  end
                end
              end
            end
          end

          div(class: "flex items-center gap-3 flex-shrink-0") do
            stat_chip(user_count, "users", :users)
            stat_chip(perm_count, "perms", :shield)
          end

          if @can_manage
            div(class: "flex items-center gap-2 flex-shrink-0 ml-2") do
              render UI::Button.new(variant: :secondary, href: edit_team_role_path(role.key),
                                   data: { turbo_frame: "drawer-frame" }) do
                render UI::Icon.new(:edit, class: ICON_SM)
                plain "Edit"
              end
              if deletable
                a(href: delete_modal_team_role_path(role.key),
                  class: "#{BTN_DANGER} inline-flex",
                  data: { turbo_frame: "modal-frame" }) do
                  render UI::Icon.new(:x, class: ICON_SM)
                  plain "Delete"
                end
              end
            end
          end
        end
      end

      def role_domain_chips(role)
        role.permissions
            .map { |p| p.key.split(".").first }
            .uniq.sort
            .map { |g| DOMAIN_LABELS.fetch(g, g.gsub("_", " ").split.map(&:capitalize).join(" ")) }
      end

      def stat_chip(count, label, icon_name)
        div(class: "inline-flex items-center gap-[5px] bg-gray-50 border border-gray-100 " \
                   "rounded-full px-[10px] py-[4px]") do
          span(class: "flex w-[10px] h-[10px] text-gray-400 flex-shrink-0") do
            render UI::Icon.new(icon_name, class: "w-full h-full")
          end
          span(class: "text-[11.5px] font-semibold text-gray-700 tabular-nums") { plain count.to_s }
          span(class: "text-[10.5px] text-gray-400") { plain label }
        end
      end

      # ── Permission matrix ──────────────────────────────────────────────────────

      def matrix_card
        all_perms = @roles.flat_map(&:permissions).uniq.sort_by(&:key)
        return if all_perms.empty?

        grouped = all_perms.group_by { |p| p.key.split(".").first }

        render UI::Card.new do |c|
          c.header("Permission matrix") do
            p(class: TYPE_CAPTION) { plain "Which roles include each permission." }
          end
          c.body(padding: false) do
            div(class: "overflow-x-auto") do
              table(class: "w-full border-collapse") do
                matrix_header
                matrix_body(grouped)
              end
            end
          end
        end
      end

      def matrix_header
        thead do
          tr(class: "border-b border-gray-100 bg-gray-50/80") do
            th(class: "#{TABLE_TH} pl-6 py-3 text-left w-[230px]") { plain "Permission" }
            @roles.each do |role|
              pip = SCOPE_PIP.fetch(role.scope.to_s, "#6b7280")
              th(class: "#{TABLE_TH} py-3 text-center px-3 min-w-[90px]") do
                div(style: "display:flex;flex-direction:column;align-items:center;gap:5px") do
                  span(style: "width:7px;height:7px;border-radius:50%;background:#{pip};flex-shrink:0")
                  span(style: "font-size:11.5px;font-weight:600;color:#{INK};white-space:nowrap;" \
                              "text-transform:none;letter-spacing:0") do
                    plain role.name
                  end
                end
              end
            end
          end
        end
      end

      def matrix_body(grouped)
        tbody do
          grouped.each do |group, perms|
            icon = GROUP_ICONS.fetch(group, :key)
            label = DOMAIN_LABELS.fetch(group, group.gsub("_", " ").split.map(&:capitalize).join(" "))

            tr(class: "bg-gray-50/60") do
              td(colspan: @roles.size + 1,
                 class: "px-6 py-[8px] border-t border-b border-gray-100") do
                div(style: "display:flex;align-items:center;gap:7px") do
                  span(style: "display:flex;width:12px;height:12px;color:#{SUBTLE_TEXT};flex-shrink:0") do
                    render UI::Icon.new(icon, class: "w-full h-full")
                  end
                  span(style: "font-size:10.5px;font-weight:700;color:#{MUTED_TEXT};" \
                              "text-transform:uppercase;letter-spacing:.06em") do
                    plain label
                  end
                  span(style: "font-size:10.5px;color:#{SUBTLE_TEXT}") do
                    plain "· #{perms.size} permission#{perms.size == 1 ? '' : 's'}"
                  end
                end
              end
            end

            perms.each do |perm|
              tr(class: "border-b border-gray-100 hover:bg-gray-50/40 transition-colors") do
                td(class: "#{TABLE_CELL} pl-6 py-[9px]") do
                  p(style: "font-size:12.5px;font-weight:500;color:#{INK};line-height:1.3;margin:0") do
                    plain perm.action.gsub("_", " ").capitalize
                  end
                  p(style: "font-size:10.5px;color:#{SUBTLE_TEXT};font-family:monospace;" \
                            "margin:2px 0 0;line-height:1") do
                    plain perm.key
                  end
                end
                @roles.each do |role|
                  granted = role.permissions.include?(perm)
                  td(class: "py-[10px] text-center px-3 #{granted ? 'bg-emerald-50/60' : ''}") do
                    if granted
                      div(class: "flex flex-col items-center gap-[4px] mx-auto w-fit") do
                        span(class: "text-[11px] font-semibold text-emerald-700 leading-none") { plain "Yes" }
                        div(class: "w-[22px] h-[2.5px] rounded-full bg-emerald-400")
                      end
                    else
                      span(class: "block w-[10px] h-px bg-gray-200 mx-auto")
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
  end
end
