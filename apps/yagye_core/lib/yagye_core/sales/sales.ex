defmodule YagyeCore.Sales do
  @moduledoc false

  alias YagyeCore.Sales.SalesLeads

  defdelegate create_lead(attrs), to: SalesLeads
  defdelegate list_leads(opts \\ []), to: SalesLeads
  defdelegate get_lead(public_id), to: SalesLeads
  defdelegate update_lead(lead, attrs), to: SalesLeads
end
