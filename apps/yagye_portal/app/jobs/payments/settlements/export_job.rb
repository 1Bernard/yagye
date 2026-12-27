# frozen_string_literal: true

module Payments
  module Settlements
    class ExportJob < ApplicationJob
      queue_as :exports

      COLUMNS = {
        "Reference"    => :settlement_code,
        "Merchant"     => ->(s) { s.respond_to?(:merchant_name) ? s.merchant_name.to_s : s.merchant_code.to_s },
        "Period start" => ->(s) { s.period_start.to_s },
        "Period end"   => ->(s) { s.period_end.to_s },
        "Net (GHS)"    => ->(s) { s.expected_net ? "%.2f" % (s.expected_net.to_i / 100.0) : "" },
        "Currency"     => :currency,
        "Provider"     => ->(s) { s.respond_to?(:provider_name) ? s.provider_name.to_s : s.provider_code.to_s },
        "Mode"         => :mode,
        "Status"       => :state,
        "Value date"   => ->(s) { s.value_date&.to_s || "" }
      }.freeze

      def perform(export_id:)
        export = PortalExport.find(export_id)
        return if export.ready? || export.failed?

        filters   = export.filters.deep_symbolize_keys
        scope     = build_scope(export, filters)
        columns   = build_columns(export)
        row_count = scope.count

        io = generate_file(export.format, scope, columns)
        export.mark_ready!(
          { io: io, filename: export.filename, content_type: content_type_for(export.format) },
          row_count: row_count
        )

        notify_ready(export)
      rescue => e
        export&.mark_failed!(e.message)
        raise
      end

      private

      def build_scope(export, filters)
        base = PortalSettlement.all
        base = if export.merchant_code.present?
          base.where(merchant_code: export.merchant_code)
        elsif filters[:mode].present?
          Payments::SettlementsQuery.with_merchant_name(base.for_portal_mode(filters[:mode]))
        else
          Payments::SettlementsQuery.with_merchant_name(base)
        end

        ::Payments::SettlementsQuery.new(base).call(
          state: filters[:state],
          from:  filters[:from],
          to:    filters[:to],
          q:     filters[:q],
          mode:  filters[:mode]
        )
      end

      def build_columns(export)
        all      = COLUMNS.dup
        selected = Array(export.filters["columns"]).map(&:to_s).reject(&:empty?)
        return all if selected.empty?

        all.select { |label, _| selected.include?(label) }
      end

      def generate_file(format, scope, columns)
        case format
        when "csv"
          StringIO.new(Exports::CsvExport.new(records: scope, columns: columns).call)
        when "xlsx"
          StringIO.new(Exports::ExcelExport.new(records: scope, columns: columns, sheet_name: "Settlements").call)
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
          body:            "Settlements export (#{export.row_count} rows) is ready to download.",
          link:            "/settlements/exports/#{export.id}/download",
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
        html = renderer.render(Payments::Settlements::ExportReadyView.new(export: export))

        Turbo::StreamsChannel.broadcast_replace_to(
          "export_#{export.id}",
          target: "export-status-#{export.id}",
          html:   html
        )
      rescue => e
        Rails.logger.warn("[Settlements::ExportJob] broadcast_ready failed: #{e.message}")
      end
    end
  end
end
