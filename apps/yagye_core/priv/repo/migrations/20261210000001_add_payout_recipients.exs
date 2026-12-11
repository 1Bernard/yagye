defmodule YagyeCore.Repo.Migrations.AddPayoutRecipients do
  use Ecto.Migration

  def change do
    create table(:payout_recipients, primary_key: false) do
      add :id, :uuid, primary_key: true, default: fragment("gen_random_uuid()")
      add :public_id, :text, null: false
      add :merchant_id, references(:merchants, type: :uuid, on_delete: :restrict), null: false
      add :mode, :text, null: false
      add :kind, :text, null: false
      add :currency, :char, size: 3, null: false
      add :recipient_name, :text, null: false
      add :account_details_encrypted, :binary, null: false
      add :fingerprint, :text, null: false
      add :label, :text
      add :active, :boolean, null: false, default: true
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:payout_recipients, [:public_id])
    create unique_index(:payout_recipients, [:merchant_id, :mode, :fingerprint])
    create index(:payout_recipients, [:merchant_id, :active])

    execute(
      "ALTER TABLE payout_recipients ADD CONSTRAINT payout_recipients_kind_check CHECK (kind IN ('bank','mobile_money'))",
      "ALTER TABLE payout_recipients DROP CONSTRAINT payout_recipients_kind_check"
    )

    execute(
      "ALTER TABLE payout_recipients ADD CONSTRAINT payout_recipients_mode_check CHECK (mode IN ('simulation','live'))",
      "ALTER TABLE payout_recipients DROP CONSTRAINT payout_recipients_mode_check"
    )

    execute(
      "ALTER TABLE payouts ALTER COLUMN destination_id DROP NOT NULL",
      "ALTER TABLE payouts ALTER COLUMN destination_id SET NOT NULL"
    )

    alter table(:payouts) do
      add :recipient_id, references(:payout_recipients, type: :uuid, on_delete: :restrict)
      add :recipient_name, :text
      add :is_disbursement, :boolean, null: false, default: false
    end

    execute(
      """
      ALTER TABLE payouts ADD CONSTRAINT payout_destination_xor_recipient CHECK (
        (destination_id IS NOT NULL AND recipient_id IS NULL) OR
        (destination_id IS NULL AND recipient_id IS NOT NULL)
      )
      """,
      "ALTER TABLE payouts DROP CONSTRAINT payout_destination_xor_recipient"
    )
  end
end
