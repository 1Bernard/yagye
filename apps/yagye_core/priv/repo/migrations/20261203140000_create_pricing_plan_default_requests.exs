defmodule YagyeCore.Repo.Migrations.CreatePricingPlanDefaultRequests do
  use Ecto.Migration

  def change do
    create table(:pricing_plan_default_requests, primary_key: false) do
      add :id, :uuid, primary_key: true, null: false, default: fragment("gen_random_uuid()")
      add :public_id, :text, null: false

      add :pricing_plan_id, references(:pricing_plans, type: :uuid, on_delete: :restrict),
        null: false

      add :status, :text, null: false, default: "pending"
      add :requested_by, :text, null: false
      add :approved_by, :text
      add :rejection_reason, :text
      add :requested_at, :utc_datetime_usec, null: false
      add :resolved_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:pricing_plan_default_requests, [:public_id])

    # Only one pending request per plan at a time
    create unique_index(
             :pricing_plan_default_requests,
             [:pricing_plan_id],
             where: "status = 'pending'",
             name: "pricing_plan_default_requests_one_pending_idx"
           )

    # SoD: approved_by cannot be the same as requested_by
    create constraint(
             :pricing_plan_default_requests,
             :approved_by_differs_from_requested_by,
             check: "approved_by IS NULL OR approved_by <> requested_by"
           )

    create constraint(
             :pricing_plan_default_requests,
             :valid_status,
             check: "status IN ('pending', 'approved', 'rejected')"
           )
  end
end
