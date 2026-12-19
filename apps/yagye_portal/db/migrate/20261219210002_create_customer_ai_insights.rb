# frozen_string_literal: true

class CreateCustomerAiInsights < ActiveRecord::Migration[8.0]
  def change
    create_table :customer_ai_insights, id: :uuid do |t|
      t.string :merchant_code, null: false
      t.string :customer_id,   null: false
      t.text   :content,       null: false
      t.jsonb  :suggested_actions, default: []
      t.datetime :generated_at
      t.timestamps
    end

    add_index :customer_ai_insights, [ :merchant_code, :customer_id ], unique: true
  end
end
