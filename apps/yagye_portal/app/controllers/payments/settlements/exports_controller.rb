# frozen_string_literal: true

module Payments
  module Settlements
    class ExportsController < ApplicationController
      def new
        authorize PortalSettlement, :index?
        render Payments::Settlements::ExportModalView.new(
          state: params[:state],
          from:  params[:from],
          to:    params[:to],
          query: params[:q],
          mode:  params[:mode]
        )
      end

      def create
        authorize PortalSettlement, :index?

        fmt    = params.dig(:export, :format).presence_in(%w[csv xlsx]) || "csv"
        preset = params.dig(:export, :date_preset)
        from, to = resolve_date_range(preset, params.dig(:export, :from), params.dig(:export, :to))

        filters = {
          state:   params[:state].presence,
          q:       params[:q].presence,
          from:    from,
          to:      to,
          mode:    params[:mode].presence || (current_user.internal_staff? ? "live" : Current.mode.presence),
          columns: Array(params.dig(:export, :columns)).reject(&:empty?).presence
        }.compact

        export = PortalExport.create!(
          user:          current_user,
          merchant_code: current_user.merchant_code,
          namespace:     "settlements",
          format:        fmt,
          filters:       filters
        )

        Payments::Settlements::ExportJob.perform_later(export_id: export.id)
        render Payments::ExportQueuedView.new(export: export)
      end

      def download
        authorize PortalSettlement, :index?
        export = PortalExport.find(params[:id])
        return redirect_to settlements_path, alert: "Export not ready." unless export.ready?
        return redirect_to settlements_path, alert: "Export has expired." unless export.file.attached?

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
