# frozen_string_literal: true

module Ops
  module Leads
    class IndexView < ApplicationComponent
      include UI::Theme

      LEAD_STATUS_COLORS = {
        "new"          => STATUS_INFO,
        "contacted"    => STATUS_PENDING,
        "qualified"    => STATUS_SUCCESS,
        "converted"    => STATUS_SUCCESS,
        "disqualified" => STATUS_NEUTRAL
      }.freeze

      def initialize(leads:, status_filter: nil)
        @leads         = leads
        @status_filter = status_filter
      end

      def view_template
        render Layout::Shell.new(
          active_nav:  :sales_leads,
          title:       "Sales Leads",
          breadcrumbs: [ { label: "Sales Leads" } ]
        ) do
          render UI::PageHeader.new(
            title:    "Sales leads",
            subtitle: "Prospects from the yagye.com contact/sales form."
          ) do
            status_filter_links
          end

          if @leads.empty?
            empty_state
          else
            leads_table
          end
        end
      end

      private

      def status_filter_links
        all_statuses = [ nil ] + PortalSalesLead::STATUSES
        div(class: "flex gap-1.5 flex-wrap") do
          all_statuses.each do |s|
            label = s ? s.capitalize : "All"
            active = @status_filter == s
            a(
              href: ops_leads_path(status: s),
              class: [
                "px-3 py-1 rounded-full text-[12px] font-medium transition-colors",
                active ? "bg-gray-900 text-white" : "bg-gray-100 text-gray-600 hover:bg-gray-200"
              ].join(" ")
            ) { plain label }
          end
        end
      end

      def empty_state
        div(class: "py-16 flex flex-col items-center gap-2") do
          span(class: "w-7 h-7 text-gray-300") { render UI::Icon.new(:users, class: "w-full h-full") }
          p(class: "text-[13px] font-medium text-gray-500 mt-1") { plain "No leads found" }
          p(class: "#{TYPE_CAPTION} text-center") { plain "No merchant applications match the current filters." }
        end
      end

      def leads_table
        render UI::Datatable.new(records: @leads, empty_message: "No leads.") do |t|
          t.column("Lead") do |lead|
            div do
              span(class: "text-[13px] font-medium text-gray-900") { plain lead.full_name }
              span(class: "block text-[12px] text-gray-500") { plain lead.email }
            end
          end

          t.column("Country") do |lead|
            span(class: TYPE_BODY) { plain lead.country }
          end

          t.column("Revenue") do |lead|
            span(class: TYPE_BODY) { plain lead.revenue_band || "—" }
          end

          t.column("Use case") do |lead|
            plain lead.use_case&.upcase || "—"
          end

          t.column("Status") do |lead|
            color = LEAD_STATUS_COLORS.fetch(lead.status, STATUS_NEUTRAL)
            span(class: "#{BADGE} #{color}") { plain lead.status_label }
          end

          t.column("Assigned to") do |lead|
            plain lead.assigned_to || "—"
          end

          t.column("Received") do |lead|
            plain fmt_date(lead.created_at)
          end

          t.actions do |lead|
            a(href: ops_lead_path(lead.lead_code), class: DROPDOWN_ITEM) do
              render UI::Icon.new(:eye, class: ICON_SM)
              plain "View"
            end
          end
        end
      end
    end
  end
end
