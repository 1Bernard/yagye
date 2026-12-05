defmodule YagyeCore.Repo.Migrations.AddSchedulingToDefaultRequests do
  use Ecto.Migration

  def change do
    alter table(:pricing_plan_default_requests) do
      # When the approver wants this to take effect — nil means immediately on approval
      add :scheduled_at, :utc_datetime_usec
      # When is_default was actually flipped (nil = not yet applied for scheduled changes)
      add :applied_at, :utc_datetime_usec
    end
  end
end
