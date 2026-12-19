defmodule YagyeCore.Customers.Schemas.CustomerFeature do
  @moduledoc false

  use YagyeCore.Shared.Schema
  import Ecto.Changeset

  alias YagyeCore.Customers.Schemas.Customer

  @valid_methods ~w[mobile_money card bank_transfer]
  @valid_trends ~w[new growing stable declining]
  @valid_churn_risks ~w[low medium high]

  @type t :: %__MODULE__{}

  schema "customer_features" do
    belongs_to :customer, Customer

    field :payment_count_30d, :integer, default: 0
    field :payment_count_90d, :integer, default: 0
    field :payment_count_total, :integer, default: 0
    field :first_payment_at, :utc_datetime_usec
    field :last_payment_at, :utc_datetime_usec
    field :days_since_last_payment, :integer

    field :preferred_method, :string

    field :invoice_count, :integer
    field :invoice_paid_count, :integer
    field :invoice_response_rate, :decimal
    field :avg_invoice_payment_days, :decimal

    field :avg_sessions_per_payment, :decimal

    field :is_lapsed, :boolean, default: false
    field :clv_trend, :string

    field :churn_score, :decimal
    field :churn_risk, :string

    field :computed_at, :utc_datetime_usec

    timestamps(inserted_at: :inserted_at)
  end

  def upsert_changeset(feature, attrs) do
    feature
    |> cast(attrs, [
      :customer_id,
      :payment_count_30d,
      :payment_count_90d,
      :payment_count_total,
      :first_payment_at,
      :last_payment_at,
      :days_since_last_payment,
      :preferred_method,
      :invoice_count,
      :invoice_paid_count,
      :invoice_response_rate,
      :avg_invoice_payment_days,
      :avg_sessions_per_payment,
      :is_lapsed,
      :clv_trend,
      :churn_score,
      :churn_risk,
      :computed_at
    ])
    |> validate_required([:customer_id, :computed_at])
    |> validate_inclusion(:preferred_method, @valid_methods, allow_nil: true)
    |> validate_inclusion(:clv_trend, @valid_trends, allow_nil: true)
    |> validate_inclusion(:churn_risk, @valid_churn_risks, allow_nil: true)
    |> foreign_key_constraint(:customer_id)
  end
end
