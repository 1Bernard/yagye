defmodule YagyeCore.Repo.Migrations.CreatePortalAllowlistTables do
  use Ecto.Migration

  def change do
    create_if_not_exists table(:portal_ip_allowlists) do
      add :merchant_code, :string, null: false
      add :cidr, :string, null: false
      add :deleted_at, :utc_datetime_usec
      add :reason, :string
      timestamps(type: :utc_datetime_usec)
    end

    create_if_not_exists table(:portal_ip_blocklists) do
      add :merchant_code, :string, null: false
      add :cidr, :string, null: false
      add :deleted_at, :utc_datetime_usec
      add :reason, :string
      timestamps(type: :utc_datetime_usec)
    end

    create_if_not_exists table(:portal_msisdn_allowlists) do
      add :merchant_code, :string, null: false
      add :msisdn, :string, null: false
      add :deleted_at, :utc_datetime_usec
      add :reason, :string
      timestamps(type: :utc_datetime_usec)
    end

    create_if_not_exists table(:portal_msisdn_blocklists) do
      add :merchant_code, :string, null: false
      add :msisdn, :string, null: false
      add :deleted_at, :utc_datetime_usec
      add :reason, :string
      timestamps(type: :utc_datetime_usec)
    end

    create_if_not_exists table(:portal_email_blocklists) do
      add :merchant_code, :string, null: false
      add :email, :string, null: false
      add :deleted_at, :utc_datetime_usec
      add :reason, :string
      timestamps(type: :utc_datetime_usec)
    end
  end
end
