defmodule YagyeCore.Repo.Migrations.UpdateValidReasonConstraintForRefunds do
  use Ecto.Migration

  def up do
    drop constraint(:refunds, :valid_reason)

    create constraint(:refunds, :valid_reason,
             check:
               "reason IN ('duplicate','fraudulent','customer_request','dispute_retracted','requested_by_merchant')"
           )
  end

  def down do
    drop constraint(:refunds, :valid_reason)

    create constraint(:refunds, :valid_reason,
             check: "reason IN ('duplicate','fraudulent','customer_request','dispute_retracted')"
           )
  end
end
