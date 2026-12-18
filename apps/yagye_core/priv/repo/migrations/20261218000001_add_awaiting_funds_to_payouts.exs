defmodule YagyeCore.Repo.Migrations.AddAwaitingFundsToPayouts do
  use Ecto.Migration

  def up do
    execute "ALTER TABLE payouts DROP CONSTRAINT payouts_state_check"

    execute """
    ALTER TABLE payouts ADD CONSTRAINT payouts_state_check CHECK (
      state IN ('scheduled','validating','reserving','submitted','paid','returned','failed','cancelled','awaiting_funds')
    )
    """
  end

  def down do
    execute "ALTER TABLE payouts DROP CONSTRAINT payouts_state_check"

    execute """
    ALTER TABLE payouts ADD CONSTRAINT payouts_state_check CHECK (
      state IN ('scheduled','validating','reserving','submitted','paid','returned','failed','cancelled')
    )
    """
  end
end
