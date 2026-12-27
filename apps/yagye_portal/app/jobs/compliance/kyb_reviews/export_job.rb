# frozen_string_literal: true

module Compliance
  module KybReviews
    class ExportJob < ApplicationJob
      queue_as :exports

      ALL_COLUMN_KEYS = [
        "Business name", "Merchant code", "Status", "Country", "Reviewer", "Submitted"
      ].freeze

      def perform(export_id:)
        export = PortalExport.find(export_id)
        return if export.ready? || export.failed?

        filters      = export.filters.deep_symbolize_keys
        applications = build_scope(export, filters).to_a
        columns      = build_columns(export, reviewer_names(applications))

        io = generate_file(export.format, applications, columns)
        export.mark_ready!(
          { io: io, filename: export.filename, content_type: content_type_for(export.format) },
          row_count: applications.size
        )

        notify_ready(export)
      rescue => e
        export&.mark_failed!(e.message)
        raise
      end

      private

      def build_scope(export, filters)
        Compliance::ApplicationsQuery.new.call(
          tab:               filters[:tab],
          q:                 filters[:q],
          from:              filters[:from],
          to:                filters[:to],
          reviewer:          filters[:reviewer],
          current_user_code: User.find(export.user_id).user_code
        )
      end

      def reviewer_names(applications)
        codes = applications.filter_map(&:reviewed_by).uniq
        return {} if codes.empty?
        User.where(user_code: codes).each_with_object({}) { |u, h| h[u.user_code] = u.full_name }
      end

      def build_columns(export, names)
        all = {
          "Business name" => ->(r) { r.legal_name.to_s },
          "Merchant code" => ->(r) { r.merchant_code.to_s },
          "Status"        => ->(r) { r.status.to_s.humanize },
          "Country"       => ->(r) { r.country.to_s },
          "Reviewer"      => ->(r) { names[r.reviewed_by] || r.reviewed_by || "Unassigned" },
          "Submitted"     => ->(r) { r.last_applied_at.strftime("%Y-%m-%d") }
        }
        selected = Array(export.filters["columns"]).map(&:to_s).reject(&:empty?)
        return all if selected.empty?
        all.select { |label, _| selected.include?(label) }
      end

      def generate_file(format, applications, columns)
        case format
        when "csv"
          StringIO.new(Exports::CsvExport.new(records: applications, columns: columns).call)
        when "xlsx"
          StringIO.new(Exports::ExcelExport.new(records: applications, columns: columns,
                                                sheet_name: "KYB Reviews").call)
        else
          raise ArgumentError, "Unknown export format: #{format}"
        end
      end

      def content_type_for(format)
        case format
        when "csv"  then "text/csv"
        when "xlsx" then "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        end
      end

      def notify_ready(export)
        Notifications::DeliveryService.schedule(
          merchant_code:   export.merchant_code,
          event_type:      "export_ready",
          title:           "Your export is ready",
          body:            "KYB Reviews export (#{export.row_count} rows) is ready to download.",
          link:            "/kyb-reviews/exports/#{export.id}/download",
          metadata:        { export_id: export.id },
          mode:            "live",
          urgency:         "info",
          source_event_id: "export:#{export.id}"
        )
        broadcast_ready(export)
      end

      def broadcast_ready(export)
        renderer = ActionController::Base.renderer.new(
          http_host: Rails.application.routes.default_url_options[:host] || "localhost"
        )
        html = renderer.render(Compliance::KybReviews::ExportReadyView.new(export: export))

        Turbo::StreamsChannel.broadcast_replace_to(
          "export_#{export.id}",
          target: "export-status-#{export.id}",
          html:   html
        )
      rescue => e
        Rails.logger.warn("[KybReviews::ExportJob] broadcast_ready failed: #{e.message}")
      end
    end
  end
end
