defmodule YagyeCore.Repo.Migrations.AddVersionToAggregateTables do
  use Ecto.Migration

  def change do
    alter table(:escrow_holds) do
      add :version, :integer, default: 0, null: false
    end

    alter table(:settlement_batches) do
      add :version, :integer, default: 0, null: false
    end

    alter table(:merchant_webhook_endpoints) do
      add :version, :integer, default: 0, null: false
    end
  end
end
