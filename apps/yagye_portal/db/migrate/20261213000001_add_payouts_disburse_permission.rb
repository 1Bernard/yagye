# frozen_string_literal: true

class AddPayoutsDisbursePermission < ActiveRecord::Migration[8.1]
  def up
    perm = Permission.create!(
      key:         "payouts.disburse",
      resource:    "payouts",
      action:      "disburse",
      description: "Initiate a disbursement directly to a pre-approved payout recipient."
    )

    %w[merchant_owner merchant_finance].each do |role_key|
      Role.where(key: role_key).each do |role|
        next if role.permissions.include?(perm)

        RolePermission.create!(role_key: role.key, permission_key: perm.key, granted_at: Time.current)
      end
    end
  end

  def down
    perm = Permission.find_by(key: "payouts.disburse")
    return unless perm

    perm.role_permissions.delete_all
    perm.destroy!
  end
end
