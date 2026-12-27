# frozen_string_literal: true

module Payments
  module Reconciliation
    class ExportJob < ApplicationJob
      queue_as :exports

      COLUMNS = {
        "Break ID"       => ->(b) { b["id"].to_s },
        "Provider"       => ->(b) { b["provider_code"].to_s },
        "Merchant"       => ->(b) { b["merchant_name"].presence || b["merchant_code"].to_s },
        "Classification" => ->(b) { b["classification"].to_s.humanize },
        "Severity"       => ->(b) { b["severity"].to_s },
        "State"          => ->(b) { b["state"].to_s },
        "Left ref"       => ->(b) { b["left_ref"].to_s },
        "Right ref"      => ->(b) { b["right_ref"].to_s },
        "Difference"     => ->(b) { b["difference"].to_s },
        "Currency"       => ->(b) { b["currency"].to_s },
        "Detected"       => ->(b) { b["detected_at"].to_s },
        "SLA due"        => ->(b) { b["sla_due_at"].to_s },
        "Assigned to"    => ->(b) { b["assigned_to"].to_s },
        "Resolution"     => ->(b) { b["resolution_code"].to_s }
      }.freeze

      def perform(export_id:)
        export = PortalExport.find(export_id)
        return if export.ready? || export.failed?

        filters = export.filters.deep_symbolize_keys
        breaks  = fetch_breaks(filters)
        columns = build_columns(export)

        io = generate_file(export.format, breaks, columns)
        export.mark_ready!(
          { io: io, filename: export.filename, content_type: content_type_for(export.format) },
          row_count: breaks.size
        )

        notify_ready(export)
      rescue => e
        export&.mark_failed!(e.message)
        raise
      end

      private

      def fetch_breaks(filters)
        api_params = {
          provider_code: filters[:provider],
          state:         filters[:state],
          severity:      filters[:severity]
        }.stringify_keys.reject { |_, v| v.blank? }

        result = CoreApiClient.new.list_all_reconciliation_breaks(api_params)
        all    = result.success? ? (result.body["data"] || []) : []
        apply_local_filters(all, filters)
      end

      def apply_local_filters(breaks, filters)
        if filters[:q].present?
          q = filters[:q].downcase
          breaks = breaks.select do |b|
            b["id"].to_s.downcase.include?(q) ||
              b["classification"].to_s.downcase.include?(q) ||
              b["provider_code"].to_s.downcase.include?(q) ||
              b["merchant_name"].to_s.downcase.include?(q) ||
              b["merchant_code"].to_s.downcase.include?(q)
          end
        end
        if filters[:from].present?
          from = Date.parse(filters[:from].to_s) rescue nil
          breaks = breaks.select { |b| b["detected_at"] && Date.parse(b["detected_at"]) >= from } if from
        end
        if filters[:to].present?
          to = Date.parse(filters[:to].to_s) rescue nil
          breaks = breaks.select { |b| b["detected_at"] && Date.parse(b["detected_at"]) <= to } if to
        end
        breaks
      end

      def build_columns(export)
        all      = COLUMNS.dup
        selected = Array(export.filters["columns"]).map(&:to_s).reject(&:empty?)
        return all if selected.empty?

        all.select { |label, _| selected.include?(label) }
      end

      def generate_file(format, breaks, columns)
        case format
        when "csv"
          StringIO.new(Exports::CsvExport.new(records: breaks, columns: columns).call)
        when "xlsx"
          StringIO.new(Exports::ExcelExport.new(records: breaks, columns: columns, sheet_name: "Recon Breaks").call)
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
          body:            "Reconciliation export (#{export.row_count} rows) is ready to download.",
          link:            "/reconciliation/exports/#{export.id}/download",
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
        html = renderer.render(Payments::Reconciliation::ExportReadyView.new(export: export))

        Turbo::StreamsChannel.broadcast_replace_to(
          "export_#{export.id}",
          target: "export-status-#{export.id}",
          html:   html
        )
      rescue => e
        Rails.logger.warn("[Reconciliation::ExportJob] broadcast_ready failed: #{e.message}")
      end
    end
  end
end
