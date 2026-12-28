# frozen_string_literal: true

module Payments
  module Customers
    class ExportJob < ApplicationJob
      queue_as :exports

      COLUMNS = {
        "Ref / ID"       => ->(c) { c["merchant_customer_ref"] || c["id"] || "" },
        "Name"           => ->(c) { c["name"].to_s },
        "Email"          => ->(c) { c["email"].to_s },
        "KYC Tier"       => ->(c) { (c["kyc_tier"] || "").gsub("_", " ").capitalize },
        "First seen via" => ->(c) { (c["first_seen_via"] || "api").humanize },
        "Registered"     => ->(c) { c["inserted_at"].to_s.first(10) }
      }.freeze

      def perform(export_id:)
        export = PortalExport.find(export_id)
        return if export.ready? || export.failed?

        filters   = export.filters.deep_symbolize_keys
        customers = fetch_customers(export.merchant_code)
        customers = apply_filters(customers, filters)
        columns   = build_columns(export)

        io = generate_file(export.format, customers, columns)
        export.mark_ready!(
          { io: io, filename: export.filename, content_type: content_type_for(export.format) },
          row_count: customers.size
        )

        notify_ready(export)
      rescue => e
        export&.mark_failed!(e.message)
        raise
      end

      private

      def fetch_customers(merchant_code)
        result = CoreApiClient.new.list_customers(merchant_code: merchant_code)
        result.success? ? (result.body["data"] || []) : []
      end

      def apply_filters(customers, filters)
        if filters[:q].present?
          q = filters[:q].to_s.downcase
          customers = customers.select do |c|
            [c["merchant_customer_ref"], c["id"], c["name"], c["msisdn"], c["email"]]
              .any? { |v| v.to_s.downcase.include?(q) }
          end
        end
        if filters[:via].present? && %w[payment_link api invoice].include?(filters[:via])
          customers = customers.select { |c| (c["first_seen_via"] || "api") == filters[:via] }
        end
        if filters[:kyc_tier].present?
          customers = customers.select { |c| c["kyc_tier"] == filters[:kyc_tier] }
        end
        if filters[:from].present?
          from_date = Date.parse(filters[:from].to_s) rescue nil
          customers = customers.select { |c| parse_date(c["inserted_at"]) >= from_date } if from_date
        end
        if filters[:to].present?
          to_date = Date.parse(filters[:to].to_s) rescue nil
          customers = customers.select { |c| parse_date(c["inserted_at"]) <= to_date } if to_date
        end
        customers
      end

      def generate_file(format, records, columns)
        case format
        when "xlsx"
          StringIO.new(Exports::ExcelExport.new(records: records, columns: columns, sheet_name: "Customers").call)
        else
          StringIO.new(Exports::CsvExport.new(records: records, columns: columns).call)
        end
      end

      def content_type_for(format)
        format == "xlsx" ? "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" : "text/csv"
      end

      def parse_date(value)
        Date.parse(value.to_s.first(10))
      rescue ArgumentError
        Date.new(1970, 1, 1)
      end

      def build_columns(export)
        all      = COLUMNS.dup
        selected = Array(export.filters["columns"]).map(&:to_s).reject(&:empty?)
        return all if selected.empty?

        all.select { |label, _| selected.include?(label) }
      end

      def notify_ready(export)
        Notifications::DeliveryService.schedule(
          merchant_code:   export.merchant_code,
          event_type:      "export_ready",
          title:           "Your export is ready",
          body:            "Customers export (#{export.row_count} rows) is ready to download.",
          link:            "/customers/exports/#{export.id}/download",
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
        html = renderer.render(Payments::Customers::ExportReadyView.new(export: export))

        Turbo::StreamsChannel.broadcast_replace_to(
          "export_#{export.id}",
          target: "export-status-#{export.id}",
          html:   html
        )
      rescue => e
        Rails.logger.warn("[Customers::ExportJob] broadcast_ready failed: #{e.message}")
      end
    end
  end
end
