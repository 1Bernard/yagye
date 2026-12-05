defmodule YagyeCore.Repo.Migrations.AddDefaultAuditToPricingPlans do
  use Ecto.Migration

  def change do
    alter table(:pricing_plans) do
      add :set_default_by, :text
      add :set_default_at, :utc_datetime_usec
    end
  end
end
