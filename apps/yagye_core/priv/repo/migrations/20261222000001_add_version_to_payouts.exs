defmodule YagyeCore.Repo.Migrations.AddVersionToPayouts do
  use Ecto.Migration

  def change do
    alter table(:payouts) do
      add :version, :integer, default: 0, null: false
    end
  end
end
