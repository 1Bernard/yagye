# frozen_string_literal: true

module Payments
  module Customers
    class ExportsController < ApplicationController
      def new
        authorize :customer, :index?, policy_class: CustomerPolicy
        render Payments::Customers::ExportModalView.new(
          via:      params[:via],
          kyc_tier: params[:kyc_tier],
          query:    params[:q]
        )
      end

      def create
        authorize :customer, :index?, policy_class: CustomerPolicy

        filters = {
          q:        params[:q].presence,
          via:      params[:via].presence,
          kyc_tier: params[:kyc_tier].presence,
          columns:  Array(params.dig(:export, :columns)).reject(&:empty?).presence
        }.compact

        export = PortalExport.create!(
          user:          current_user,
          merchant_code: current_user.merchant_code,
          namespace:     "customers",
          format:        "csv",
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
    end
  end
end
