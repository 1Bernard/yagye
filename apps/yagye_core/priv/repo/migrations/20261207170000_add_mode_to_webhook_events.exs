defmodule YagyeCore.Repo.Migrations.AddModeToWebhookEvents do
  use Ecto.Migration

  def change do
    alter table(:webhook_events) do
      add :mode, :string, default: "simulation", null: false
    end

    create index(:webhook_events, [:mode])
  end
end
