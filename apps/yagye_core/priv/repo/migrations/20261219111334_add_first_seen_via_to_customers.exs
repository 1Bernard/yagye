defmodule YagyeCore.Repo.Migrations.AddFirstSeenViaToCustomers do
  use Ecto.Migration

  def change do
    alter table(:customers) do
      add :first_seen_via, :text, null: false, default: "api"
    end

    create constraint(:customers, :customers_first_seen_via_check,
             check: "first_seen_via IN ('payment_link', 'api', 'invoice')"
           )
  end
end
