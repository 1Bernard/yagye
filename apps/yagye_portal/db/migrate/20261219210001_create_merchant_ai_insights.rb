# frozen_string_literal: true

class CreateMerchantAiInsights < ActiveRecord::Migration[8.0]
  def change
    create_table :merchant_ai_insights, id: :uuid do |t|
      t.string   :merchant_code, null: false
      t.jsonb    :insights,      null: false, default: []
      t.string   :model_version
      t.datetime :generated_at
      t.timestamps
    end

    add_index :merchant_ai_insights, :merchant_code, unique: true
  end
end
