# frozen_string_literal: true

module Team
  module Users
    class ExportModalView < ApplicationComponent
      ALL_COLUMNS = [
        "Full name", "Email", "Type", "Roles", "Last active", "Joined"
      ].freeze

      PRESETS = [
        { value: "all_time",      label: "All time",
          range: -> { nil } },
        { value: "current_month", label: "Current month",
          range: -> { "#{Date.current.beginning_of_month.strftime('%b %-d')} – today" } },
        { value: "last_7_days",   label: "Last 7 days",
          range: -> { "#{(Date.current - 7).strftime('%b %-d')} – today" } },
        { value: "last_4_weeks",  label: "Last 4 weeks",
          range: -> { "#{(Date.current - 28).strftime('%b %-d')} – today" } },
        { value: "last_month",    label: "Last month",
          range: -> { last = Date.current - 1.month; "#{last.beginning_of_month.strftime('%b %-d')} – #{last.end_of_month.strftime('%b %-d')}" } },
        { value: "custom",        label: "Custom range",
          range: -> { nil } }
      ].freeze

      def initialize(role: nil, query: nil, from: nil, to: nil)
        @role  = role
        @query = query
        @from  = from
        @to    = to
      end

      def view_template
        render UI::ExportModal.new(
          title:          "Export team members",
          form_action:    team_users_exports_create_path,
          columns:        ALL_COLUMNS,
          date_label:     "Date range (joined date)",
          presets:        PRESETS,
          default_preset: "all_time",
          hidden_fields:  { role: @role, q: @query, from: @from, to: @to },
          from:           @from,
          to:             @to
        )
      end
    end
  end
end
