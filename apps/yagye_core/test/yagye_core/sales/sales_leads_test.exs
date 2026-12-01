defmodule YagyeCore.Sales.SalesLeadsTest do
  use YagyeCore.DataCase, async: true

  alias YagyeCore.Sales

  @valid_attrs %{
    email: "kofi@acme.com",
    first_name: "Kofi",
    last_name: "Mensah",
    country: "GH",
    revenue_band: "Less than $100,000",
    job_level: "Director",
    job_function: "Product",
    use_case: "psp",
    marketing_opt_in: true,
    source: "web_form"
  }

  describe "create_lead/1" do
    test "creates a lead with a sl_ public_id" do
      assert {:ok, lead} = Sales.create_lead(@valid_attrs)

      assert String.starts_with?(lead.public_id, "sl_")
      assert lead.status == "new"
      assert lead.email == "kofi@acme.com"
      assert lead.first_name == "Kofi"
      assert lead.country == "GH"
      assert lead.marketing_opt_in == true
    end

    test "returns error on missing required fields" do
      assert {:error, changeset} = Sales.create_lead(%{email: "x@y.com"})
      assert %{first_name: _, last_name: _, country: _} = errors_on(changeset)
    end

    test "returns error on invalid email" do
      attrs = Map.put(@valid_attrs, :email, "not-an-email")
      assert {:error, changeset} = Sales.create_lead(attrs)
      assert %{email: _} = errors_on(changeset)
    end

    test "returns error on invalid use_case" do
      attrs = Map.put(@valid_attrs, :use_case, "unknown")
      assert {:error, changeset} = Sales.create_lead(attrs)
      assert %{use_case: _} = errors_on(changeset)
    end

    test "emits a lead.created outbox event" do
      assert {:ok, lead} = Sales.create_lead(@valid_attrs)

      outbox =
        YagyeCore.Repo.one!(
          from(m in YagyeCore.Outbox.Schemas.OutboxMessage,
            where: m.aggregate_id == ^lead.id and m.event_type == "lead.created"
          )
        )

      assert outbox.destination == "kafka:yagye.leads.v1"
      assert outbox.envelope["payload"]["lead_code"] == lead.public_id
    end
  end

  describe "get_lead/1" do
    test "returns the lead by public_id" do
      {:ok, lead} = Sales.create_lead(@valid_attrs)

      assert {:ok, found} = Sales.get_lead(lead.public_id)
      assert found.id == lead.id
    end

    test "returns not_found for unknown public_id" do
      assert {:error, :not_found} = Sales.get_lead("sl_ghost")
    end
  end

  describe "list_leads/1" do
    test "returns all leads newest first" do
      {:ok, _l1} = Sales.create_lead(Map.put(@valid_attrs, :email, "a@acme.com"))
      {:ok, _l2} = Sales.create_lead(Map.put(@valid_attrs, :email, "b@acme.com"))

      leads = Sales.list_leads()
      assert length(leads) >= 2
    end

    test "filters by status" do
      {:ok, lead} = Sales.create_lead(@valid_attrs)
      Sales.update_lead(lead, %{status: "contacted"})

      new_leads = Sales.list_leads(status: "new")
      contacted_leads = Sales.list_leads(status: "contacted")

      assert Enum.any?(contacted_leads, &(&1.id == lead.id))
      refute Enum.any?(new_leads, &(&1.id == lead.id))
    end
  end

  describe "update_lead/2" do
    test "transitions status and sets assigned_to" do
      {:ok, lead} = Sales.create_lead(@valid_attrs)

      assert {:ok, updated} =
               Sales.update_lead(lead, %{status: "contacted", assigned_to: "ops:ana_001"})

      assert updated.status == "contacted"
      assert updated.assigned_to == "ops:ana_001"
    end

    test "rejects invalid status" do
      {:ok, lead} = Sales.create_lead(@valid_attrs)

      assert {:error, changeset} = Sales.update_lead(lead, %{status: "bogus"})
      assert %{status: _} = errors_on(changeset)
    end
  end
end
