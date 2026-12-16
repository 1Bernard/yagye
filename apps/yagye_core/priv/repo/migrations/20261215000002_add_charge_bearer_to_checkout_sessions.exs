defmodule YagyeCore.Repo.Migrations.AddChargeBearerToCheckoutSessions do
  use Ecto.Migration

  def change do
    alter table(:checkout_sessions) do
      add :charge_bearer, :text, null: false, default: "merchant"
    end

    create constraint(:checkout_sessions, :charge_bearer_valid,
             check: "charge_bearer IN ('merchant', 'customer')"
           )
  end
end
