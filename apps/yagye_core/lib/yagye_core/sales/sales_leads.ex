defmodule YagyeCore.Sales.SalesLeads do
  @moduledoc false

  import Ecto.Query

  alias YagyeCore.Outbox
  alias YagyeCore.Repo
  alias YagyeCore.Sales.Schemas.SalesLead

  @doc """
  Creates a new sales lead and emits a lead.created outbox event atomically.
  Returns {:ok, lead} or {:error, changeset}.
  """
  def create_lead(attrs) do
    public_id = "sl_#{Uniq.UUID.uuid7()}"
    source = attrs[:source] || attrs["source"] || "web_form"

    changeset =
      %SalesLead{}
      |> SalesLead.changeset(Map.merge(attrs, %{public_id: public_id, source: source}))

    Ecto.Multi.new()
    |> Ecto.Multi.insert(:lead, changeset)
    |> Ecto.Multi.insert(:outbox, fn %{lead: lead} ->
      Outbox.build_changeset(
        lead,
        "lead.created",
        %{
          lead_code: lead.public_id,
          email: lead.email,
          first_name: lead.first_name,
          last_name: lead.last_name,
          country: lead.country,
          revenue_band: lead.revenue_band,
          job_level: lead.job_level,
          job_function: lead.job_function,
          use_case: lead.use_case,
          source: lead.source,
          marketing_opt_in: lead.marketing_opt_in
        },
        destination: "kafka:yagye.leads.v1"
      )
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{lead: lead}} -> {:ok, lead}
      {:error, :lead, changeset, _} -> {:error, changeset}
      {:error, _, _, _} -> {:error, :outbox_failed}
    end
  end

  @doc """
  Returns a paginated list of leads, most recent first.
  """
  def list_leads(opts \\ []) do
    status = Keyword.get(opts, :status)
    limit = Keyword.get(opts, :limit, 50)

    SalesLead
    |> maybe_filter_status(status)
    |> order_by([l], desc: l.inserted_at)
    |> limit(^limit)
    |> Repo.all()
  end

  @doc """
  Fetches a lead by public_id. Returns {:ok, lead} or {:error, :not_found}.
  """
  def get_lead(public_id) do
    case Repo.get_by(SalesLead, public_id: public_id) do
      nil -> {:error, :not_found}
      lead -> {:ok, lead}
    end
  end

  @doc """
  Updates a lead's status or assignment fields.
  """
  def update_lead(lead, attrs) do
    lead
    |> SalesLead.update_changeset(attrs)
    |> Repo.update()
  end

  defp maybe_filter_status(query, nil), do: query
  defp maybe_filter_status(query, status), do: where(query, [l], l.status == ^status)
end
