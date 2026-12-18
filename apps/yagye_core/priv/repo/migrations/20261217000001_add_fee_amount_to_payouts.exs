defmodule YagyeCore.Repo.Migrations.AddFeeAmountToPayouts do
  use Ecto.Migration

  def change do
    alter table(:payouts) do
      add :fee_amount, :integer, null: false, default: 0
    end
  end
end
