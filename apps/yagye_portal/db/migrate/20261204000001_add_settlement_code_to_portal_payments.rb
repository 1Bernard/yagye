# frozen_string_literal: true

class AddSettlementCodeToPortalPayments < ActiveRecord::Migration[8.0]
  def change
    add_column :portal_payments, :settlement_code, :text

    add_index :portal_payments, :settlement_code

    add_foreign_key :portal_payments, :portal_settlements,
                    column:      :settlement_code,
                    primary_key: :settlement_code,
                    on_delete:   :nullify
  end
end
