# frozen_string_literal: true

module Payments
  module Customers
    class ExportsController < ApplicationController
      def new
        authorize :customer, :index?, policy_class: CustomerPolicy
        render Payments::Customers::ExportModalView.new(
          via:      params[:via],
          kyc_tier: params[:kyc_tier],
          query:    params[:q],
          from:     params[:from],
          to:       params[:to]
        )
      end

      def create
        authorize :customer, :index?, policy_class: CustomerPolicy

        preset = params.dig(:export, :date_preset)
        from, to = resolve_date_range(preset, params.dig(:export, :from), params.dig(:export, :to))

        format = %w[csv xlsx].include?(params.dig(:export, :format)) ? params.dig(:export, :format) : "csv"

        filters = {
          q:        params[:q].presence,
          via:      params[:via].presence,
          kyc_tier: params[:kyc_tier].presence,
          from:     from,
          to:       to,
          columns:  Array(params.dig(:export, :columns)).reject(&:empty?).presence
        }.compact

        export = PortalExport.create!(
          user:          current_user,
          merchant_code: current_user.merchant_code,
          namespace:     "customers",
          format:        format,
          filters:       filters
        )

        Payments::Customers::ExportJob.perform_later(export_id: export.id)
        render Payments::ExportQueuedView.new(export: export)
      end

      def download
        authorize :customer, :index?, policy_class: CustomerPolicy
        export = PortalExport.find(params[:id])
        return redirect_to customers_path, alert: "Export not ready." unless export.ready?
        return redirect_to customers_path, alert: "Export has expired." unless export.file.attached?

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
