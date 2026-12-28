# frozen_string_literal: true

module Payments
  module Disbursements
    class ExportJob < ApplicationJob
      queue_as :exports

      COLUMNS = {
        "Ref"         => :payout_code,
        "Recipient"   => ->(d) { d.recipient_name.to_s },
        "Amount (GHS)" => ->(d) { "%.2f" % (d.amount.to_i / 100.0) },
        "Fee (GHS)"   => ->(d) { d.fee_amount.to_i > 0 ? "%.2f" % (d.fee_amount.to_i / 100.0) : "" },
        "Kind"        => ->(d) { d.destination_type == "bank" ? "Bank" : "Mobile Money" },
        "Status"      => :state,
        "Date"        => ->(d) { d.last_applied_at&.strftime("%Y-%m-%d") || "" }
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
        scope = PortalPayout.disbursements.where(merchant_code: export.merchant_code)
        scope = scope.where(state: filters[:state])                           if filters[:state].present?
        scope = scope.where("last_applied_at >= ?", filters[:from])          if filters[:from].present?
        scope = scope.where("last_applied_at <= ?", filters[:to])            if filters[:to].present?
        if filters[:q].present?
          q     = "%#{ActiveRecord::Base.sanitize_sql_like(filters[:q].to_s.strip)}%"
          scope = scope.where("payout_code ILIKE :q OR recipient_name ILIKE :q", q: q)
        end
        scope.order(last_applied_at: :desc)
      end

      def build_columns(export)
        all      = COLUMNS.dup
        selected = Array(export.filters["columns"]).map(&:to_s).reject(&:empty?)
        return all if selected.empty?

        all.select { |label, _| selected.include?(label) }
      end

      def generate_file(format, scope, columns)
        case format
        when "xlsx"
          StringIO.new(Exports::ExcelExport.new(records: scope, columns: columns, sheet_name: "Disbursements").call)
        else
          StringIO.new(Exports::CsvExport.new(records: scope, columns: columns).call)
        end
      end

      def content_type_for(format)
        format == "xlsx" ? "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" : "text/csv"
      end

      def notify_ready(export)
        Notifications::DeliveryService.schedule(
          merchant_code:   export.merchant_code,
          event_type:      "export_ready",
          title:           "Your export is ready",
          body:            "Disbursements export (#{export.row_count} rows) is ready to download.",
          link:            "/disbursements/exports/#{export.id}/download",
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
        html = renderer.render(Payments::Disbursements::ExportReadyView.new(export: export))
        Turbo::StreamsChannel.broadcast_replace_to(
          "export_#{export.id}",
          target: "export-status-#{export.id}",
          html:   html
        )
      rescue => e
        Rails.logger.warn("[Disbursements::ExportJob] broadcast_ready failed: #{e.message}")
      end
    end
  end
end
