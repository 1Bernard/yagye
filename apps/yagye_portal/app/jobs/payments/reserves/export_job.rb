# frozen_string_literal: true

module Payments
  module Reserves
    class ExportJob < ApplicationJob
      queue_as :exports

      COLUMNS = {
        "Payment ID"   => ->(h) { h["payment_public_id"].presence || h["payment_id"].to_s },
        "Reference"    => ->(h) { h["payment_reference"].to_s },
        "Amount (GHS)" => ->(h) { "%.2f" % (h["amount"].to_i / 100.0) },
        "Status"       => ->(h) { h["state"].to_s },
        "Held on"      => ->(h) { h["held_at"].to_s },
        "Release date" => ->(h) { h["release_at"].to_s },
        "Released on"  => ->(h) { h["released_at"].to_s },
        "Drawn on"     => ->(h) { h["drawn_at"].to_s }
      }.freeze

      def perform(export_id:)
        export = PortalExport.find(export_id)
        return if export.ready? || export.failed?

        filters = export.filters.deep_symbolize_keys
        holds   = fetch_holds(export, filters)
        columns = build_columns(export)

        io = generate_file(export.format, holds, columns)
        export.mark_ready!(
          { io: io, filename: export.filename, content_type: content_type_for(export.format) },
          row_count: holds.size
        )

        notify_ready(export)
      rescue => e
        export&.mark_failed!(e.message)
        raise
      end

      private

      def fetch_holds(export, filters)
        result = CoreApiClient.new.export_reserve_holds(
          export.merchant_code,
          q:    filters[:q],
          from: filters[:from],
          to:   filters[:to]
        )
        result.success? ? (result.body["holds"] || []) : []
      end

      def build_columns(export)
        all      = COLUMNS.dup
        selected = Array(export.filters["columns"]).map(&:to_s).reject(&:empty?)
        return all if selected.empty?

        all.select { |label, _| selected.include?(label) }
      end

      def generate_file(format, holds, columns)
        case format
        when "csv"
          StringIO.new(Exports::CsvExport.new(records: holds, columns: columns).call)
        when "xlsx"
          StringIO.new(Exports::ExcelExport.new(records: holds, columns: columns, sheet_name: "Reserve Holds").call)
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
          body:            "Reserve holds export (#{export.row_count} rows) is ready to download.",
          link:            "/reserves/exports/#{export.id}/download",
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
        html = renderer.render(Payments::Reserves::ExportReadyView.new(export: export))

        Turbo::StreamsChannel.broadcast_replace_to(
          "export_#{export.id}",
          target: "export-status-#{export.id}",
          html:   html
        )
      rescue => e
        Rails.logger.warn("[Reserves::ExportJob] broadcast_ready failed: #{e.message}")
      end
    end
  end
end
