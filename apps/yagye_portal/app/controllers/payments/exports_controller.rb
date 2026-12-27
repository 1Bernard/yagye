# frozen_string_literal: true

module Payments
  class ExportsController < ApplicationController
    def new
      authorize Payment, :export?
      render Payments::ExportModalView.new(
        can_view_pii:  policy(Payment).view_customer_pii?,
        mode:          params[:mode],
        from:          params[:from],
        to:            params[:to],
        date_op:       params[:date_op],
        date_last_n:   params[:date_last_n],
        date_last_unit: params[:date_last_unit],
        status:        params[:status],
        method:        params[:method],
        provider:      params[:provider],
        currency:      params[:currency],
        risk:          params[:risk],
        amount_min:    params[:amount_min],
        amount_max:    params[:amount_max]
      )
    end

    def create
      authorize Payment, :export?

      fmt    = params.dig(:export, :format).presence_in(%w[csv xlsx]) || "csv"
      preset = params.dig(:export, :date_preset)
      from, to = resolve_date_range(preset, params.dig(:export, :from), params.dig(:export, :to))

      filters = {
        from:          from,
        to:            to,
        mode:          params[:mode].presence_in(%w[live test simulation all]) || Current.mode.presence,
        status:        params[:status].presence,
        method:        params[:method].presence,
        provider:      params[:provider].presence,
        currency:      params[:currency].presence,
        risk:          params[:risk].presence,
        amount_min:    params[:amount_min].presence,
        amount_max:    params[:amount_max].presence,
        can_view_pii:  policy(Payment).view_customer_pii?,
        columns:       Array(params.dig(:export, :columns)).reject(&:empty?).presence
      }.compact

      export = PortalExport.create!(
        user:          current_user,
        merchant_code: current_user.merchant_code,
        namespace:     "payments",
        format:        fmt,
        filters:       filters
      )

      Payments::ExportJob.perform_later(export_id: export.id)

      render Payments::ExportQueuedView.new(export: export)
    end

    def download
      authorize Payment, :export?
      export = PortalExport.find(params[:id])
      return redirect_to payments_path, alert: "Export not ready yet." unless export.ready?
      return redirect_to payments_path, alert: "Export has expired." unless export.file.attached?

      send_data export.file.download,
                filename:    export.filename,
                type:        export.file.content_type,
                disposition: "attachment"
    end

    private

    def resolve_date_range(preset, custom_from, custom_to)
      today = Date.current
      case preset
      when "today"
        [ today.iso8601, today.iso8601 ]
      when "current_month"
        [ today.beginning_of_month.iso8601, today.iso8601 ]
      when "last_7_days"
        [ (today - 7).iso8601, today.iso8601 ]
      when "last_4_weeks"
        [ (today - 28).iso8601, today.iso8601 ]
      when "last_month"
        last = today - 1.month
        [ last.beginning_of_month.iso8601, last.end_of_month.iso8601 ]
      when "current_filter"
        [ params[:from].presence, params[:to].presence ]
      else
        [ custom_from.presence, custom_to.presence ]
      end
    end
  end
end
