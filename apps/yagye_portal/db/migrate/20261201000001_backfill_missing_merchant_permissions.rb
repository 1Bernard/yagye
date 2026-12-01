# frozen_string_literal: true

# Seeds added payments.manage, account.manage_payout_destinations, and
# developers.manage_allowlists to the grant matrix but never created the
# corresponding Permission rows or RolePermission grants for existing DBs.
# This migration closes that gap so merchant owners can access invoices and
# payment links and so the roles & permissions matrix is accurate.
class BackfillMissingMerchantPermissions < ActiveRecord::Migration[8.1]
  MISSING_PERMISSIONS = [
    {
      key:         "payments.manage",
      resource:    "payments",
      action:      "manage",
      description: "Create and manage payment links, invoices, and split rules."
    },
    {
      key:         "account.manage_payout_destinations",
      resource:    "account",
      action:      "manage_payout_destinations",
      description: "Add, remove, and set the default payout destination. Owner only — prevents any team member from redirecting where settlement funds are sent."
    },
    {
      key:         "developers.manage_allowlists",
      resource:    "developers",
      action:      "manage_allowlists",
      description: "Manage IP, MSISDN, and email allowlists and blocklists."
    }
  ].freeze

  MISSING_GRANTS = {
    "merchant_owner"    => %w[payments.manage account.manage_payout_destinations developers.manage_allowlists],
    "merchant_finance"  => %w[payments.manage],
    "merchant_developer" => %w[developers.manage_allowlists]
  }.freeze

  # Descriptions that were updated in seeds.rb after the initial seed run.
  ROLE_DESCRIPTION_UPDATES = {
    "merchant_owner"    => "Full access including payout account management, team, API keys, and dispute approval.",
    "merchant_finance"  => "Payments, payouts, settlements, invoices and payment links. Can request early payouts.",
    "merchant_developer" => "API keys, webhooks, payment view, and allowlist management. No financial actions.",
    "merchant_support"  => "View payments with full customer details. Submit dispute evidence drafts."
  }.freeze

  def up
    now = Time.current

    MISSING_PERMISSIONS.each do |attrs|
      Permission.find_or_create_by!(key: attrs[:key]) do |p|
        p.resource    = attrs[:resource]
        p.action      = attrs[:action]
        p.description = attrs[:description]
        p.created_at  = now
      end
    end

    MISSING_GRANTS.each do |role_key, perm_keys|
      perm_keys.each do |perm_key|
        RolePermission.find_or_create_by!(role_key: role_key, permission_key: perm_key) do |rp|
          rp.granted_at = now
        end
      end
    end

    ROLE_DESCRIPTION_UPDATES.each do |role_key, description|
      Role.where(key: role_key).update_all(description: description)
    end
  end

  def down
    MISSING_GRANTS.each do |role_key, perm_keys|
      perm_keys.each do |perm_key|
        RolePermission.where(role_key: role_key, permission_key: perm_key).delete_all
      end
    end

    MISSING_PERMISSIONS.each do |attrs|
      Permission.where(key: attrs[:key]).destroy_all
    end
  end
end
