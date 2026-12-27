# frozen_string_literal: true

module Payments
  class ExportJob < ApplicationJob
    queue_as :exports

    COLUMNS = {
      "Reference"      => :reference,
      "Date"           => ->(p) { p.created_at.strftime("%Y-%m-%d %H:%M") },
      "Amount (GHS)"   => ->(p) { "%.2f" % (p.amount / 100.0) },
      "Fee (GHS)"      => ->(p) { p.fee_amount ? ("%.2f" % (p.fee_amount / 100.0)) : "" },
      "Net (GHS)"      => ->(p) { p.net_amount ? ("%.2f" % (p.net_amount / 100.0)) : "" },
      "Currency"       => :currency,
      "Status"         => :status,
      "Provider"       => :provider,
      "Payment Method" => :payment_method,
      "Mode"           => :mode,
      "Payment ID"     => :core_payment_id
    }.freeze

    PII_COLUMNS = {
      "Customer MSISDN" => :customer_msisdn,
      "Customer Email"  => :customer_email
    }.freeze

    def perform(export_id:)
      export = PortalExport.find(export_id)
      return if export.ready? || export.failed?

      filters  = export.filters.deep_symbolize_keys
      scope    = build_scope(export, filters)
      columns  = build_columns(export)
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
      user = export.user
      base = Payment.where(merchant_code: export.merchant_code)
      Payments::TransactionsQuery.new(base).call(filters)
    end

    def build_columns(export)
      all = COLUMNS.dup
      all.merge!(PII_COLUMNS) if export.filters["can_view_pii"]

      selected = Array(export.filters["columns"]).map(&:to_s).reject(&:empty?)
      return all if selected.empty?

      all.select { |label, _| selected.include?(label) }
    end

    def generate_file(format, scope, columns)
      case format
      when "csv"
        content = Exports::CsvExport.new(records: scope, columns: columns).call
        StringIO.new(content)
      when "xlsx"
        bytes = Exports::ExcelExport.new(records: scope, columns: columns, sheet_name: "Payments").call
        StringIO.new(bytes)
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
        body:            "#{export.namespace.capitalize} export (#{export.row_count} rows) is ready to download.",
        link:            "/payments/exports/#{export.id}/download",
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
      html = renderer.render(Payments::ExportReadyView.new(export: export))

      Turbo::StreamsChannel.broadcast_replace_to(
        "export_#{export.id}",
        target: "export-status-#{export.id}",
        html:   html
      )
    rescue => e
      Rails.logger.warn("[ExportJob] broadcast_ready failed: #{e.message}")
    end
  end
end
