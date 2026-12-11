defmodule YagyeCore.Repo.Migrations.MakeProviderCredentialBaseUrlNullable do
  use Ecto.Migration

  def change do
    alter table(:provider_credentials) do
      modify :base_url, :string, null: true, default: ""
    end
  end
end
