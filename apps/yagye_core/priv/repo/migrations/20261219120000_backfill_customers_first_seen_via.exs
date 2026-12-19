defmodule YagyeCore.Repo.Migrations.BackfillCustomersFirstSeenVia do
  use Ecto.Migration

  def up do
    # Pass 1: invoice — customer's first invoice predates or equals their first payment,
    # or they have no payments at all.
    execute("""
    UPDATE customers c
    SET first_seen_via = 'invoice'
    WHERE c.first_seen_via = 'api'
      AND EXISTS (
        SELECT 1 FROM invoices i WHERE i.customer_id = c.id
      )
      AND (
        NOT EXISTS (SELECT 1 FROM payments p WHERE p.customer_id = c.id)
        OR
        (SELECT MIN(i2.inserted_at) FROM invoices i2 WHERE i2.customer_id = c.id) <=
        (SELECT MIN(p2.inserted_at) FROM payments p2 WHERE p2.customer_id = c.id)
      )
    """)

    # Pass 2: payment_link — customer's earliest payment came through a checkout session
    # that was opened from a payment link (and not already classified as invoice).
    execute("""
    UPDATE customers c
    SET first_seen_via = 'payment_link'
    WHERE c.first_seen_via = 'api'
      AND EXISTS (
        SELECT 1
        FROM payments p
        JOIN checkout_sessions cs ON cs.payment_id = p.id
        WHERE p.customer_id = c.id
          AND cs.payment_link_id IS NOT NULL
          AND p.inserted_at = (
            SELECT MIN(p2.inserted_at) FROM payments p2 WHERE p2.customer_id = c.id
          )
      )
    """)
  end

  def down do
    execute(
      "UPDATE customers SET first_seen_via = 'api' WHERE first_seen_via IN ('invoice', 'payment_link')"
    )
  end
end
