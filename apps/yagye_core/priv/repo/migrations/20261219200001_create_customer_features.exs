defmodule YagyeCore.Repo.Migrations.CreateCustomerFeatures do
  use Ecto.Migration

  def change do
    create table(:customer_features, primary_key: false) do
      add :id, :uuid, primary_key: true, default: fragment("gen_random_uuid()")

      add :customer_id, references(:customers, type: :uuid, on_delete: :delete_all), null: false

      # Recency & volume (count-based; volumes surfaced from payments table on demand)
      add :payment_count_30d, :integer, null: false, default: 0
      add :payment_count_90d, :integer, null: false, default: 0
      add :payment_count_total, :integer, null: false, default: 0
      add :first_payment_at, :utc_datetime_usec
      add :last_payment_at, :utc_datetime_usec
      add :days_since_last_payment, :integer

      # Method preference
      add :preferred_method, :text

      # Invoice intelligence (NULL when customer has no invoices)
      add :invoice_count, :integer
      add :invoice_paid_count, :integer
      add :invoice_response_rate, :decimal, precision: 5, scale: 4
      add :avg_invoice_payment_days, :decimal, precision: 8, scale: 2

      # Checkout engagement (NULL when customer has no invoice sessions)
      add :avg_sessions_per_payment, :decimal, precision: 8, scale: 2

      # Segment signals
      add :is_lapsed, :boolean, null: false, default: false
      add :clv_trend, :text

      add :computed_at, :utc_datetime_usec, null: false

      timestamps(inserted_at: :inserted_at)
    end

    create unique_index(:customer_features, [:customer_id])
    create index(:customer_features, [:last_payment_at])
  end
end
