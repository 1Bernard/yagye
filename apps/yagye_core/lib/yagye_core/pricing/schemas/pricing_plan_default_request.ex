defmodule YagyeCore.Pricing.Schemas.PricingPlanDefaultRequest do
  @moduledoc false

  use YagyeCore.Shared.Schema
  import Ecto.Changeset

  @public_id_prefix "pdr_"

  schema "pricing_plan_default_requests" do
    field(:public_id, :string)
    field(:status, :string, default: "pending")
    field(:requested_by, :string)
    field(:approved_by, :string)
    field(:rejection_reason, :string)
    field(:requested_at, :utc_datetime_usec)
    field(:resolved_at, :utc_datetime_usec)
    # When the approver wants the change to take effect; nil = apply immediately on approval
    field(:scheduled_at, :utc_datetime_usec)
    # When is_default was actually flipped; nil = not yet applied (scheduled pending)
    field(:applied_at, :utc_datetime_usec)

    belongs_to(:pricing_plan, YagyeCore.Pricing.Schemas.PricingPlan,
      type: Uniq.UUID,
      foreign_key: :pricing_plan_id
    )

    timestamps(inserted_at: :inserted_at, updated_at: false)
  end

  def create_changeset(req, attrs) do
    req
    |> cast(attrs, [:pricing_plan_id, :requested_by])
    |> validate_required([:pricing_plan_id, :requested_by])
    |> put_change(:requested_at, DateTime.utc_now())
    |> unique_constraint(:public_id)
    |> unique_constraint(:pricing_plan_id,
      name: :pricing_plan_default_requests_one_pending_idx,
      message: "already has a pending request"
    )
    |> put_public_id()
  end

  # approve_changeset/3 — opts: [scheduled_at: %DateTime{} | nil]
  # When scheduled_at is nil (or in the past/today), sets applied_at immediately.
  # When scheduled_at is a future DateTime, the Oban worker will apply it later.
  def approve_changeset(req, actor, opts \\ []) do
    scheduled_at = Keyword.get(opts, :scheduled_at)

    attrs =
      if scheduled_at do
        %{
          status: "approved",
          approved_by: actor,
          resolved_at: DateTime.utc_now(),
          scheduled_at: scheduled_at
        }
      else
        %{
          status: "approved",
          approved_by: actor,
          resolved_at: DateTime.utc_now(),
          applied_at: DateTime.utc_now()
        }
      end

    req
    |> change(attrs)
    |> validate_sod(actor)
  end

  # Called by PricingPlanDefaultActivationWorker when the scheduled_at date arrives
  def apply_changeset(req) do
    change(req, %{applied_at: DateTime.utc_now()})
  end

  def reject_changeset(req, actor, reason) do
    req
    |> change(%{
      status: "rejected",
      approved_by: actor,
      rejection_reason: reason,
      resolved_at: DateTime.utc_now()
    })
    |> validate_sod(actor)
  end

  defp validate_sod(changeset, actor) do
    requested_by = get_field(changeset, :requested_by)

    if requested_by && requested_by == actor do
      add_error(changeset, :approved_by, "cannot be same as requested_by (SoD violation)")
    else
      changeset
    end
  end

  defp put_public_id(%Ecto.Changeset{valid?: true} = cs) do
    put_change(cs, :public_id, @public_id_prefix <> Uniq.UUID.uuid7())
  end

  defp put_public_id(cs), do: cs
end
