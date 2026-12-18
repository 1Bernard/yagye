###############################################################################
# seeds_pricing.exs  (formerly seeds_pricing_and_customers.exs)
#
# Seeds the platform default pricing plan and its rules.
# Safe to re-run — all inserts are idempotent.
#
# Plan assignment to individual merchants happens through the onboarding flow,
# not here.  No merchant-specific, customer, or settlement data is seeded.
###############################################################################

import Ecto.Query

alias YagyeCore.Repo
alias YagyeCore.Pricing.Schemas.{PricingPlan, PricingRule}

IO.puts("\n=== Platform pricing seed ===\n")

# ── 1. Platform default plan ──────────────────────────────────────────────────

plan =
  case Repo.get_by(PricingPlan, name: "Standard GHS", version: 1) do
    %PricingPlan{} = existing ->
      IO.puts("Pricing plan: already exists (#{existing.public_id})")
      existing

    nil ->
      {:ok, p} =
        %PricingPlan{}
        |> Ecto.Changeset.change(%{
          public_id:      "plan_" <> Uniq.UUID.uuid7(),
          name:           "Standard GHS",
          version:        1,
          currency:       "GHS",
          fee_mode:       "deducted",
          monthly_fee:    0,
          status:         "active",
          effective_from: ~U[2026-01-01 00:00:00.000000Z],
          inserted_at:    DateTime.utc_now()
        })
        |> Repo.insert()

      IO.puts("Pricing plan: created (#{p.public_id})")
      p
  end

# Activate if still in draft (handles plans created before status was added).
plan =
  if plan.status == "draft" do
    {:ok, activated} = plan |> Ecto.Changeset.change(%{status: "active"}) |> Repo.update()
    IO.puts("Pricing plan: activated (was draft)")
    activated
  else
    plan
  end

# ── 2. Pricing rules ──────────────────────────────────────────────────────────

rules_config = [
  # Default catch-all — any method / any provider
  %{method: nil,             provider_code: nil,           percentage_bps: 150, fixed_amount: 50,  minimum_fee: 50,  maximum_fee: 5000, specificity: 0, fee_kind: "psp_margin"},
  # MoMo — any provider
  %{method: "mobile_money",  provider_code: nil,           percentage_bps: 150, fixed_amount: 50,  minimum_fee: 50,  maximum_fee: 5000, specificity: 1, fee_kind: "psp_margin"},
  # MTN MoMo specifically
  %{method: "mobile_money",  provider_code: "mtn_momo_gh", percentage_bps: 175, fixed_amount: 50,  minimum_fee: 50,  maximum_fee: 5000, specificity: 3, fee_kind: "psp_margin"},
  # Bank transfer — flat fee
  %{method: "bank_transfer", provider_code: nil,           percentage_bps: 0,   fixed_amount: 200, minimum_fee: 200, maximum_fee: 200,  specificity: 1, fee_kind: "psp_margin"},
  # Card — higher MDR
  %{method: "card",          provider_code: nil,           percentage_bps: 290, fixed_amount: 0,   minimum_fee: 100, maximum_fee: nil,  specificity: 1, fee_kind: "psp_margin"},
  # Disbursement — flat fee per disbursement (ops can tune)
  %{method: "disbursement",  provider_code: nil,           percentage_bps: 0,   fixed_amount: 100, minimum_fee: 100, maximum_fee: 100,  specificity: 1, fee_kind: "disbursement_fee"},
]

now = DateTime.utc_now()

{inserted, _} =
  Enum.reduce(rules_config, {0, now}, fn cfg, {count, ts} ->
    exists? =
      Repo.exists?(
        from r in PricingRule,
          where: r.plan_id == ^plan.id and is_nil(r.deleted_at),
          where: fragment("coalesce(?, '')", r.method) == fragment("coalesce(?, '')", ^cfg[:method]),
          where: fragment("coalesce(?, '')", r.provider_code) == fragment("coalesce(?, '')", ^cfg[:provider_code])
      )

    if exists? do
      {count, ts}
    else
      %PricingRule{}
      |> Ecto.Changeset.change(Map.merge(cfg, %{plan_id: plan.id, rounding: "half_up", inserted_at: ts}))
      |> Repo.insert!()

      {count + 1, ts}
    end
  end)

if inserted == 0 do
  IO.puts("Pricing rules: all #{length(rules_config)} already exist — skipping")
else
  IO.puts("Pricing rules: inserted #{inserted} new rule(s)")
end

IO.puts("\n=== Done ===\n")
