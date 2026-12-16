defmodule YagyeCore.Repo.Migrations.AddChargeBearerToPaymentLinks do
  use Ecto.Migration

  def change do
    alter table(:payment_links) do
      add :charge_bearer, :text, null: false, default: "merchant"
    end

    create constraint(:payment_links, :charge_bearer_valid,
             check: "charge_bearer IN ('merchant', 'customer')"
           )
  end
end
