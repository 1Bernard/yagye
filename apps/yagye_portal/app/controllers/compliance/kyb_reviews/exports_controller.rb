# frozen_string_literal: true

module Compliance
  module KybReviews
    class ExportsController < ApplicationController
      def new
        authorize :kyb_reviews, :index?
        render Compliance::KybReviews::ExportModalView.new(
          tab:      params[:tab],
          reviewer: params[:reviewer],
          from:     params[:from],
          to:       params[:to],
          query:    params[:q]
        )
      end

      def create
        authorize :kyb_reviews, :index?

        fmt    = params.dig(:export, :format).presence_in(%w[csv xlsx]) || "csv"
        preset = params.dig(:export, :date_preset)
        from, to = resolve_date_range(preset, params.dig(:export, :from), params.dig(:export, :to))

        filters = {
          tab:      params[:tab].presence,
          reviewer: params[:reviewer].presence_in(%w[unassigned mine]),
          q:        params[:q].presence,
          from:     from,
          to:       to,
          columns:  Array(params.dig(:export, :columns)).reject(&:empty?).presence
        }.compact

        export = PortalExport.create!(
          user:          current_user,
          merchant_code: current_user.merchant_code.presence || "ops",
          namespace:     "kyb_reviews",
          format:        fmt,
          filters:       filters
        )

        Compliance::KybReviews::ExportJob.perform_later(export_id: export.id)
        render Payments::ExportQueuedView.new(export: export)
      end

      def download
        authorize :kyb_reviews, :index?
        export = PortalExport.find(params[:id])
        return redirect_to kyb_reviews_path, alert: "Export not ready." unless export.ready?
        return redirect_to kyb_reviews_path, alert: "Export has expired." unless export.file.attached?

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
