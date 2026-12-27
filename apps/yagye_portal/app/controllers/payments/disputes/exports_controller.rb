# frozen_string_literal: true

module Payments
  module Disputes
    class ExportsController < ApplicationController
      def new
        authorize :disputes, :index?
        render Payments::Disputes::ExportModalView.new(
          tab:       params[:tab],
          reason:    params[:reason],
          from:      params[:from],
          to:        params[:to],
          mode:      params[:mode],
          can_view_pii: current_user.internal_staff?
        )
      end

      def create
        authorize :disputes, :index?

        fmt    = params.dig(:export, :format).presence_in(%w[csv xlsx]) || "csv"
        preset = params.dig(:export, :date_preset)
        from, to = resolve_date_range(preset, params.dig(:export, :from), params.dig(:export, :to))

        filters = {
          tab:          params[:tab].presence_in(%w[all open won lost]),
          reason:       params[:reason].presence,
          from:         from,
          to:           to,
          mode:         params[:mode].presence_in(%w[live simulation all]) || Current.mode.presence,
          can_view_pii: current_user.internal_staff?,
          columns:      Array(params.dig(:export, :columns)).reject(&:empty?).presence
        }.compact

        export = PortalExport.create!(
          user:          current_user,
          merchant_code: current_user.merchant_code,
          namespace:     "disputes",
          format:        fmt,
          filters:       filters
        )

        Payments::Disputes::ExportJob.perform_later(export_id: export.id)
        render Payments::ExportQueuedView.new(export: export)
      end

      def download
        authorize :disputes, :index?
        export = PortalExport.find(params[:id])
        return redirect_to disputes_path, alert: "Export not ready." unless export.ready?
        return redirect_to disputes_path, alert: "Export has expired." unless export.file.attached?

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
