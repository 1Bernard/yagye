# frozen_string_literal: true

module Team
  module Users
    class ExportJob < ApplicationJob
      queue_as :exports

      COLUMNS = {
        "Full name"   => ->(u) { u.full_name },
        "Email"       => ->(u) { u.email },
        "Type"        => ->(u) { u.kind == "internal_staff" ? "Staff" : "Merchant" },
        "Roles"       => ->(u) { u.roles.map(&:name).join(", ") },
        "Last active" => ->(u) { u.last_sign_in_at&.strftime("%Y-%m-%d") },
        "Joined"      => ->(u) { u.created_at.strftime("%Y-%m-%d") }
      }.freeze

      def perform(export_id)
        export = PortalExport.find(export_id)
        f      = export.filters.symbolize_keys

        users = build_scope(export, f)
        klass = export.format == "xlsx" ? Exports::ExcelExport : Exports::CsvExport
        cols  = f[:columns].presence&.then { |c| COLUMNS.slice(*c) } || COLUMNS
        data  = klass.new(records: users, columns: cols).generate
        export.file.attach(io: StringIO.new(data), filename: "team-users.#{export.format}")
        export.mark_ready!(users.size)

        Turbo::StreamsChannel.broadcast_replace_to(
          "exports_#{export.user_id}",
          target: "export-status-#{export.id}",
          html:   ApplicationController.render(
                    Team::Users::ExportReadyView.new(export: export),
                    layout: false
                  )
        )
      rescue => e
        export&.mark_failed!(e.message)
      end

      private

      def build_scope(export, f)
        base = if export.user.internal_staff?
                 User.all
               else
                 User.joins(:merchant_memberships)
                     .where(merchant_memberships: { merchant_code: export.merchant_code, state: "active" })
               end
        Team::UsersQuery.new(base).call(f)
      end
    end
  end
end
