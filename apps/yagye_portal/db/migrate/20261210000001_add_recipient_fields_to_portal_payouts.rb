# frozen_string_literal: true

class AddRecipientFieldsToPortalPayouts < ActiveRecord::Migration[8.1]
  def change
    add_column :portal_payouts, :recipient_name, :text
    add_column :portal_payouts, :is_disbursement, :boolean, null: false, default: false
  end
end
