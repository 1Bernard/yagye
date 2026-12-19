defmodule YagyeCore.Repo.Migrations.AddChurnScoreToCustomerFeatures do
  use Ecto.Migration

  def change do
    alter table(:customer_features) do
      add :churn_score, :decimal, precision: 5, scale: 4
      add :churn_risk, :string, size: 10
    end
  end
end
