defmodule YagyeCore.Repo.Migrations.AddSecretEncryptedToApiKeys do
  use Ecto.Migration

  def change do
    alter table(:api_keys) do
      add :secret_encrypted, :text
    end
  end
end
