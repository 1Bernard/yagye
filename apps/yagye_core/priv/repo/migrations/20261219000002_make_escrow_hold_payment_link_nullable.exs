defmodule YagyeCore.Repo.Migrations.MakeEscrowHoldPaymentLinkNullable do
  use Ecto.Migration

  def change do
    alter table(:escrow_holds) do
      modify :payment_link_id, :uuid, null: true
    end
  end
end
