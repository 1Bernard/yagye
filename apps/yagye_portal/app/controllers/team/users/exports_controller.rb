# frozen_string_literal: true

module Team
  module Users
    class ExportsController < ApplicationController
      def new
        authorize User, :index?
        render Team::Users::ExportModalView.new(role: params[:role], query: params[:q])
      end

      def create
        authorize User, :index?
        fmt      = params.dig(:export, :format).presence_in(%w[csv xlsx]) || "csv"
        preset   = params.dig(:export, :date_preset)
        from, to = resolve_date_range(preset, params.dig(:export, :from), params.dig(:export, :to))
        filters  = {
          q:       params[:q].presence,
          role:    params[:role].presence,
          from:    from,
          to:      to,
          columns: Array(params.dig(:export, :columns)).reject(&:empty?).presence
        }.compact
        export = PortalExport.create!(
          user:          current_user,
          merchant_code: current_user.merchant_code,
          namespace:     "Team::Users",
          format:        fmt,
          filters:       filters
        )
        Team::Users::ExportJob.perform_later(export.id.to_s)
        render json: { export_id: export.id }, status: :accepted
      end

      def download
        authorize User, :index?
        export = PortalExport.find_by!(id: params[:id], user: current_user)
        return redirect_to team_users_path, alert: "Export not ready." unless export.ready?
        send_data export.file.download,
                  filename:    "team-users-#{Date.current}.#{export.format}",
                  type:        export.format == "xlsx" ? "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" : "text/csv",
                  disposition: "attachment"
      end
    end
  end
end
