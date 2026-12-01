defmodule YagyeCore.Repo.Migrations.CreateSalesLeads do
  use Ecto.Migration

  def change do
    create table(:sales_leads, primary_key: false) do
      add :id, :uuid, primary_key: true, null: false
      add :public_id, :text, null: false
      add :status, :text, null: false, default: "new"

      add :email, :text, null: false
      add :first_name, :text, null: false
      add :last_name, :text, null: false
      add :phone, :text
      add :country, :char, size: 2, null: false

      add :revenue_band, :text
      add :job_level, :text
      add :job_function, :text
      add :use_case, :text
      add :website_url, :text
      add :notes, :text
      add :marketing_opt_in, :boolean, null: false, default: false

      add :source, :text, null: false, default: "web_form"
      add :assigned_to, :text
      add :contacted_at, :utc_datetime_usec
      add :qualified_at, :utc_datetime_usec
      add :converted_merchant_id, :uuid

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:sales_leads, [:public_id])
    create index(:sales_leads, [:email])
    create index(:sales_leads, [:status])
    create index(:sales_leads, [:inserted_at])

    create constraint(:sales_leads, :valid_status,
             check: "status IN ('new','contacted','qualified','converted','disqualified')"
           )

    create constraint(:sales_leads, :valid_source,
             check: "source IN ('web_form','referral','event','inbound_email')"
           )
  end
end
