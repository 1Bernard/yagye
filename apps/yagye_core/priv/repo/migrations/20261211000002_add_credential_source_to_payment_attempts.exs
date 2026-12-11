defmodule YagyeCore.Repo.Migrations.AddCredentialSourceToPaymentAttempts do
  use Ecto.Migration

  def change do
    alter table(:payment_attempts) do
      add :credential_source, :text, null: false, default: "platform"
    end

    create constraint(:payment_attempts, :payment_attempts_credential_source_check,
             check: "credential_source IN ('platform', 'merchant')"
           )
  end
end
