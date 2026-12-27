# frozen_string_literal: true

module Merchants
  class ExportJob < ApplicationJob
    queue_as :exports

    def perform(export_id:)
      export = PortalExport.find(export_id)
      return if export.ready? || export.failed?

      filters  = export.filters.deep_symbolize_keys
      merchants = build_scope(filters).to_a
      columns  = build_columns(export)

      io = generate_file(export.format, merchants, columns)
      export.mark_ready!(
        { io: io, filename: export.filename, content_type: content_type_for(export.format) },
        row_count: merchants.size
      )

      notify_ready(export)
    rescue => e
      export&.mark_failed!(e.message)
      raise
    end

    private

    def build_scope(filters)
      query_mode = filters[:mode].presence_in(%w[live simulation])
      Merchants::MerchantsQuery.new.call(
        status:  filters[:status],
        country: filters[:country],
        q:       filters[:q],
        from:    filters[:from],
        to:      filters[:to],
        mode:    query_mode
      )
    end

    def build_columns(export)
      all = {
        "Business name" => ->(r) { r.legal_name.to_s },
        "Merchant code" => ->(r) { r.merchant_code.to_s },
        "Country"       => ->(r) { r.country.to_s },
        "Status"        => ->(r) { r.status.to_s.humanize },
        "Applied"       => ->(r) { r.last_applied_at.strftime("%Y-%m-%d") },
        "Industry"      => ->(r) { r.industry.to_s }
      }
      selected = Array(export.filters["columns"]).map(&:to_s).reject(&:empty?)
      return all if selected.empty?
      all.select { |label, _| selected.include?(label) }
    end

    def generate_file(format, merchants, columns)
      case format
      when "csv"
        StringIO.new(Exports::CsvExport.new(records: merchants, columns: columns).call)
      when "xlsx"
        StringIO.new(Exports::ExcelExport.new(records: merchants, columns: columns,
                                               sheet_name: "Merchants").call)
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
        body:            "Merchants export (#{export.row_count} rows) is ready to download.",
        link:            "/merchants/exports/#{export.id}/download",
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
      html = renderer.render(Merchants::ExportReadyView.new(export: export))

      Turbo::StreamsChannel.broadcast_replace_to(
        "export_#{export.id}",
        target: "export-status-#{export.id}",
        html:   html
      )
    rescue => e
      Rails.logger.warn("[Merchants::ExportJob] broadcast_ready failed: #{e.message}")
    end
  end
end
