# frozen_string_literal: true

class CreatePortalExports < ActiveRecord::Migration[8.0]
  def change
    create_table :portal_exports, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.references :user,          type: :uuid, null: false, foreign_key: true
      t.text        :merchant_code, null: false
      t.text        :namespace,     null: false, default: "payments"
      t.text        :format,        null: false              # "csv" | "xlsx"
      t.text        :status,        null: false, default: "pending"  # pending | ready | failed
      t.integer     :row_count
      t.text        :error_message
      t.jsonb       :filters,       null: false, default: {}
      t.datetime    :expires_at

      t.timestamps
    end

    add_index :portal_exports, [:merchant_code, :created_at]
    add_index :portal_exports, [:user_id, :status]
  end
end
