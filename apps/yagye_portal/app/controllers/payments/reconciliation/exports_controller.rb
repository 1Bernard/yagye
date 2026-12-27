# frozen_string_literal: true

module Payments
  module Reconciliation
    class ExportsController < ApplicationController
      def new
        authorize :reconciliation, :index?
        render Payments::Reconciliation::ExportModalView.new(
          provider: params[:provider],
          state:    params[:state],
          severity: params[:severity],
          from:     params[:from],
          to:       params[:to],
          query:    params[:q]
        )
      end

      def create
        authorize :reconciliation, :index?

        fmt    = params.dig(:export, :format).presence_in(%w[csv xlsx]) || "csv"
        preset = params.dig(:export, :date_preset)
        from, to = resolve_date_range(preset, params.dig(:export, :from), params.dig(:export, :to))

        filters = {
          provider: params[:provider].presence,
          state:    params[:state].presence,
          severity: params[:severity].presence,
          q:        params[:q].presence,
          from:     from,
          to:       to,
          columns:  Array(params.dig(:export, :columns)).reject(&:empty?).presence
        }.compact

        export = PortalExport.create!(
          user:          current_user,
          merchant_code: current_user.merchant_code,
          namespace:     "reconciliation",
          format:        fmt,
          filters:       filters
        )

        Payments::Reconciliation::ExportJob.perform_later(export_id: export.id)
        render Payments::ExportQueuedView.new(export: export)
      end

      def download
        authorize :reconciliation, :index?
        export = PortalExport.find(params[:id])
        return redirect_to reconciliation_path, alert: "Export not ready." unless export.ready?
        return redirect_to reconciliation_path, alert: "Export has expired." unless export.file.attached?

        send_data export.file.download,
                  filename:    export.filename,
                  type:        export.file.content_type,
                  disposition: "attachment"
      end

      private

      def resolve_date_range(preset, custom_from, custom_to)
        today = Date.current
        case preset
        when "today"          then [ today.iso8601, today.iso8601 ]
        when "last_7_days"    then [ (today - 7).iso8601, today.iso8601 ]
        when "last_4_weeks"   then [ (today - 28).iso8601, today.iso8601 ]
        when "current_month"  then [ today.beginning_of_month.iso8601, today.iso8601 ]
        when "last_month"
          last = today - 1.month
          [ last.beginning_of_month.iso8601, last.end_of_month.iso8601 ]
        when "current_filter" then [ params[:from].presence, params[:to].presence ]
        else                       [ custom_from.presence, custom_to.presence ]
        end
      end
    end
  end
end
