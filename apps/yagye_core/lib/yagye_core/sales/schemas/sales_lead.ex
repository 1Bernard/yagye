defmodule YagyeCore.Sales.Schemas.SalesLead do
  @moduledoc false
  use YagyeCore.Shared.Schema
  import Ecto.Changeset

  @valid_statuses ~w[new contacted qualified converted disqualified]
  @valid_sources ~w[web_form referral event inbound_email]
  @valid_use_cases ~w[psp orch both]

  schema "sales_leads" do
    field :public_id, :string
    field :status, :string, default: "new"

    field :email, :string
    field :first_name, :string
    field :last_name, :string
    field :phone, :string
    field :country, :string

    field :revenue_band, :string
    field :job_level, :string
    field :job_function, :string
    field :use_case, :string
    field :website_url, :string
    field :notes, :string
    field :marketing_opt_in, :boolean, default: false

    field :source, :string, default: "web_form"
    field :assigned_to, :string
    field :contacted_at, :utc_datetime_usec
    field :qualified_at, :utc_datetime_usec
    field :converted_merchant_id, Uniq.UUID

    timestamps()
  end

  @required ~w[public_id email first_name last_name country]a
  @optional ~w[
    status phone revenue_band job_level job_function use_case
    website_url notes marketing_opt_in source assigned_to
    contacted_at qualified_at converted_merchant_id
  ]a

  def changeset(lead, attrs) do
    lead
    |> cast(attrs, @required ++ @optional)
    |> validate_required(@required)
    |> validate_format(:email, ~r/\A[^@\s]+@[^@\s]+\z/)
    |> validate_length(:country, is: 2)
    |> validate_inclusion(:status, @valid_statuses)
    |> validate_inclusion(:source, @valid_sources)
    |> validate_inclusion(:use_case, @valid_use_cases ++ [nil])
    |> unique_constraint(:public_id)
    |> unique_constraint(:email,
      message: "a lead with this email already exists",
      name: :sales_leads_email_index
    )
  end

  def update_changeset(lead, attrs) do
    lead
    |> cast(attrs, [
      :status,
      :assigned_to,
      :contacted_at,
      :qualified_at,
      :converted_merchant_id,
      :notes
    ])
    |> validate_inclusion(:status, @valid_statuses)
  end
end
