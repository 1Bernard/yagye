# frozen_string_literal: true

class AddFeeAmountToPortalPayouts < ActiveRecord::Migration[8.0]
  def change
    add_column :portal_payouts, :fee_amount, :bigint, null: false, default: 0
  end
end
