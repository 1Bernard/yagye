defmodule YagyeCore.Repo.Migrations.AddDefaultChargeBearerToMerchantCheckoutConfigs do
  use Ecto.Migration

  def change do
    alter table(:merchant_checkout_configs) do
      add :default_charge_bearer, :string, null: false, default: "merchant"
    end
  end
end
