# frozen_string_literal: true

class CreateMerchantAdvisories < ActiveRecord::Migration[8.0]
  def change
    create_table :merchant_advisories do |t|
      t.text    :merchant_code,            null: false
      t.date    :week_start,               null: false
      t.date    :week_end,                 null: false
      t.bigint  :total_revenue_minor,      default: 0, null: false
      t.integer :payment_count,            default: 0, null: false
      t.integer :success_count,            default: 0, null: false
      t.integer :failed_count,             default: 0, null: false
      t.decimal :success_rate,             precision: 5, scale: 4
      t.bigint  :prev_revenue_minor,       default: 0, null: false
      t.integer :prev_payment_count,       default: 0, null: false
      t.decimal :revenue_delta_pct,        precision: 7, scale: 2
      t.decimal :payment_delta_pct,        precision: 7, scale: 2
      t.text    :peak_day_name
      t.text    :peak_hour_label
      t.decimal :mtn_share,               precision: 5, scale: 4
      t.decimal :airteltigo_share,        precision: 5, scale: 4
      t.integer :new_customer_count,       default: 0, null: false
      t.integer :returning_customer_count, default: 0, null: false
      t.integer :lapsed_customer_count,    default: 0, null: false
      t.integer :completed_live_weeks,     default: 0, null: false
      t.text    :insight_text
      t.datetime :insight_generated_at

      t.timestamps
    end

    add_index :merchant_advisories, [ :merchant_code, :week_end ], unique: true
    add_index :merchant_advisories, :merchant_code
  end
end
