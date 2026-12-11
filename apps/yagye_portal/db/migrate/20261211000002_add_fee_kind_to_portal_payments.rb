# frozen_string_literal: true

class AddFeeKindToPortalPayments < ActiveRecord::Migration[8.0]
  def change
    add_column :portal_payments, :fee_kind, :text, default: "psp_margin"
  end
end
