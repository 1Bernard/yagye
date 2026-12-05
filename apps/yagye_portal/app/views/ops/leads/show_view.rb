# frozen_string_literal: true

module Ops
  module Leads
    class ShowView < ApplicationComponent
      include UI::Theme

      LEAD_STATUS_COLORS = {
        "new"          => STATUS_INFO,
        "contacted"    => STATUS_PENDING,
        "qualified"    => STATUS_SUCCESS,
        "converted"    => STATUS_SUCCESS,
        "disqualified" => STATUS_NEUTRAL
      }.freeze

      def initialize(lead:)
        @lead = lead
      end

      def view_template
        render Layout::Shell.new(
          active_nav:  :sales_leads,
          title:       @lead.full_name,
          breadcrumbs: [
            { label: "Sales Leads", path: ops_leads_path },
            { label: @lead.full_name }
          ]
        ) do
          render UI::PageHeader.new(title: @lead.full_name) do
            color = LEAD_STATUS_COLORS.fetch(@lead.status, STATUS_NEUTRAL)
            span(class: "#{BADGE} #{color}") { plain @lead.status_label }
          end

          div(class: "mt-6 grid grid-cols-1 md:grid-cols-3 gap-6") do
            contact_section
            qualification_section
            ops_section
          end
        end
      end

      private

      def contact_section
        div(class: "md:col-span-1") do
          render UI::Card.new do |c|
            c.header("Contact")
            c.body do
              detail_row("Email",     @lead.email)
              detail_row("Name",      @lead.full_name)
              detail_row("Phone",     @lead.phone || "—")
              detail_row("Country",   @lead.country)
              detail_row("Website",   @lead.website_url || "—")
              detail_row("Source",    @lead.source.humanize)
              detail_row("Received",  fmt_datetime(@lead.created_at))
              detail_row("Marketing", @lead.marketing_opt_in ? "Yes" : "No")
            end
          end
        end
      end

      def qualification_section
        div(class: "md:col-span-1") do
          render UI::Card.new do |c|
            c.header("Qualification")
            c.body do
              detail_row("Revenue band",  @lead.revenue_band || "—")
              detail_row("Job level",     @lead.job_level || "—")
              detail_row("Job function",  @lead.job_function || "—")
              detail_row("Use case",      @lead.use_case&.upcase || "—")
              if @lead.notes.present?
                div(class: "pt-3 border-t border-gray-100 mt-3") do
                  p(class: "text-[11px] font-semibold uppercase tracking-widest text-gray-400 mb-1") { plain "Notes" }
                  p(class: TYPE_BODY) { plain @lead.notes }
                end
              end
            end
          end
        end
      end

      def ops_section
        div(class: "md:col-span-1") do
          render UI::Card.new do |c|
            c.header("Ops actions")
            c.body do
              form(
                action: ops_lead_path(@lead.lead_code),
                method: :post,
                data: { turbo: false }
              ) do
                input(type: :hidden, name: "_method", value: "patch")
                input(type: :hidden, name: "authenticity_token", value: form_authenticity_token)

                div(class: "space-y-3") do
                  div do
                    label(for: "status", class: "block text-[12px] font-medium text-gray-700 mb-1") { plain "Status" }
                    select(
                      id: "status",
                      name: "portal_sales_lead[status]",
                      class: "w-full rounded-lg border border-gray-300 px-3 py-2 text-[13px] text-gray-900"
                    ) do
                      PortalSalesLead::STATUSES.each do |s|
                        selected = s == @lead.status
                        option(value: s, selected: (selected ? "" : nil)) { plain s.capitalize }
                      end
                    end
                  end

                  div do
                    label(for: "assigned_to", class: "block text-[12px] font-medium text-gray-700 mb-1") { plain "Assigned to" }
                    input(
                      type: :text,
                      id: "assigned_to",
                      name: "portal_sales_lead[assigned_to]",
                      value: @lead.assigned_to.to_s,
                      placeholder: "ops user code…",
                      class: "w-full rounded-lg border border-gray-300 px-3 py-2 text-[13px]"
                    )
                  end

                  div do
                    label(for: "notes", class: "block text-[12px] font-medium text-gray-700 mb-1") { plain "Internal notes" }
                    textarea(
                      id: "notes",
                      name: "portal_sales_lead[notes]",
                      rows: 4,
                      class: "w-full rounded-lg border border-gray-300 px-3 py-2 text-[13px]"
                    ) { plain @lead.notes.to_s }
                  end

                  button(
                    type: :submit,
                    class: "w-full rounded-lg bg-gray-900 text-white text-[13px] font-semibold py-2.5 hover:bg-gray-700 transition-colors"
                  ) { plain "Save changes" }
                end
              end
            end
          end
        end
      end

      def detail_row(label, value)
        div(class: "flex justify-between py-2 border-b border-gray-50 last:border-0") do
          span(class: "text-[12px] text-gray-500") { plain label }
          span(class: "text-[13px] text-gray-900 font-medium") { plain value.to_s }
        end
      end
    end
  end
end
