defmodule YagyeCore.Repo.Migrations.AddEscrowDefaultsToMerchantCheckoutConfigs do
  use Ecto.Migration

  def change do
    alter table(:merchant_checkout_configs) do
      add :escrow_enabled, :boolean, default: false, null: false
      add :escrow_auto_release_days, :integer, default: 7, null: false
      add :escrow_dispute_window_hours, :integer, default: 48, null: false
    end
  end
end
