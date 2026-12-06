defmodule YagyeCoreWeb.Controllers.Internal.LeadsController do
  @moduledoc false
  use YagyeCoreWeb, :controller

  alias YagyeCore.Sales
  alias YagyeCoreWeb.Response

  action_fallback YagyeCoreWeb.FallbackController

  def create(conn, params) do
    attrs = %{
      email: params["email"],
      first_name: params["first_name"],
      last_name: params["last_name"],
      phone: params["phone"],
      country: (params["country"] || "GH") |> String.upcase(),
      revenue_band: params["revenue_band"],
      job_level: params["job_level"],
      job_function: params["job_function"],
      use_case: params["use_case"],
      website_url: params["website_url"],
      notes: params["notes"],
      marketing_opt_in: params["marketing_opt_in"] || false,
      source: params["source"] || "web_form"
    }

    with {:ok, lead} <- Sales.create_lead(attrs) do
      Response.created(conn, %{
        object: "sales_lead",
        lead_code: lead.public_id,
        status: lead.status
      })
    end
  end

  def index(conn, params) do
    status = params["status"]
    limit = min(parse_int(params["limit"] || "50", 50), 200)
    leads = Sales.list_leads(status: status, limit: limit)

    Response.ok(conn, %{
      object: "list",
      data:
        Enum.map(leads, fn l ->
          %{
            lead_code: l.public_id,
            status: l.status,
            email: l.email,
            first_name: l.first_name,
            last_name: l.last_name,
            country: l.country,
            revenue_band: l.revenue_band,
            use_case: l.use_case,
            source: l.source,
            inserted_at: l.inserted_at
          }
        end)
    })
  end

  defp parse_int(val, default) do
    case Integer.parse(to_string(val)) do
      {n, ""} -> n
      _ -> default
    end
  end
end
