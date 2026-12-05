defmodule YagyeCore.Repo.Migrations.AddIsDefaultToPricingPlans do
  use Ecto.Migration

  def change do
    alter table(:pricing_plans) do
      add :is_default, :boolean, null: false, default: false
    end

    # Only one plan may be the platform default at a time.
    # Enforced at the DB level with a partial unique index on the true case.
    create unique_index(:pricing_plans, [:is_default],
             where: "is_default = true",
             name: :pricing_plans_one_default_idx
           )
  end
end
