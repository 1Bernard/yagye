defmodule YagyeCore.Repo.Migrations.AddScanStatusToKybDocuments do
  use Ecto.Migration

  def change do
    alter table(:kyb_documents) do
      add :scan_status, :string
    end
  end
end
