defmodule YagyeCore.Repo.Migrations.SetDefaultAllowedMethodsMobileMoneyOnly do
  use Ecto.Migration

  def change do
    alter table(:merchant_checkout_configs) do
      modify :allowed_methods, {:array, :text},
        null: false,
        default: ["mobile_money"]
    end
  end
end
