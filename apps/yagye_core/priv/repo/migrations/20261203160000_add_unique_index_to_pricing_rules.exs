defmodule YagyeCore.Repo.Migrations.AddUniqueIndexToPricingRules do
  use Ecto.Migration

  # Prevents two active rules on the same plan from having identical match dimensions.
  # Uses COALESCE to treat NULL fields as sentinel values so the index covers them.
  # amount_min/max use -1 (impossible real value since fees are positive bigint pesewas).
  def up do
    execute("""
    CREATE UNIQUE INDEX pricing_rules_unique_active_dimensions
    ON pricing_rules (
      plan_id,
      COALESCE(method, ''),
      COALESCE(provider_code, ''),
      COALESCE(card_brand, ''),
      COALESCE(region, ''),
      COALESCE(amount_min, -1),
      COALESCE(amount_max, -1)
    )
    WHERE deleted_at IS NULL
    """)
  end

  def down do
    execute("DROP INDEX IF EXISTS pricing_rules_unique_active_dimensions")
  end
end
