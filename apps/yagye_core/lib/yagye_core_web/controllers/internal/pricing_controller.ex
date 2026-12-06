defmodule YagyeCoreWeb.Controllers.Internal.PricingController do
  @moduledoc false

  use YagyeCoreWeb, :controller

  alias YagyeCore.Merchants
  alias YagyeCore.Pricing
  alias YagyeCoreWeb.Response

  action_fallback YagyeCoreWeb.FallbackController

  # GET /internal/pricing-plans
  def list_plans(conn, _params) do
    {:ok, plans} = Pricing.list_plans()
    Response.ok(conn, %{object: "list", data: Enum.map(plans, &plan_summary/1)})
  end

  # POST /internal/pricing-plans
  def create_plan(conn, params) do
    actor = get_req_header(conn, "x-actor-code") |> List.first("system")

    attrs = %{
      name: params["name"],
      version: parse_int_opt(params["version"]),
      currency: params["currency"],
      fee_mode: params["fee_mode"],
      monthly_fee: parse_int_opt(params["monthly_fee"]),
      effective_from: params["effective_from"],
      created_by: actor
    }

    case Pricing.create_plan(attrs) do
      {:ok, plan} ->
        conn |> put_status(:created) |> json(plan_summary(plan))

      {:error, %Ecto.Changeset{} = cs} ->
        errors = Ecto.Changeset.traverse_errors(cs, fn {msg, _} -> msg end)

        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "validation_failed", details: errors})
    end
  end

  # GET /internal/pricing-plans/:plan_id
  def get_plan(conn, %{"plan_id" => plan_id}) do
    case Pricing.get_plan(plan_id) do
      {:ok, plan} -> Response.ok(conn, plan_data(plan))
      {:error, :not_found} -> conn |> put_status(:not_found) |> json(%{error: "plan_not_found"})
    end
  end

  # POST /internal/pricing-plans/:plan_id/activate
  def activate_plan(conn, %{"plan_id" => plan_id}) do
    actor = get_req_header(conn, "x-actor-code") |> List.first("system")

    case Pricing.activate_plan(plan_id, actor) do
      {:ok, plan} ->
        Response.ok(conn, plan_summary(plan))

      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "plan_not_found"})

      {:error, %Ecto.Changeset{} = cs} ->
        errors = Ecto.Changeset.traverse_errors(cs, fn {msg, _} -> msg end)

        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "validation_failed", details: errors})
    end
  end

  # POST /internal/pricing-plans/:plan_id/request-default
  def request_default_plan(conn, %{"plan_id" => plan_id}) do
    actor = get_req_header(conn, "x-actor-code") |> List.first("system")

    case Pricing.request_default_plan(plan_id, actor) do
      {:ok, req} ->
        conn |> put_status(:created) |> json(default_request_data(req))

      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "plan_not_found"})

      {:error, :not_active} ->
        conn |> put_status(:unprocessable_entity) |> json(%{error: "plan_not_active"})

      {:error, :already_pending} ->
        conn |> put_status(:conflict) |> json(%{error: "already_pending"})

      {:error, %Ecto.Changeset{} = cs} ->
        errors = Ecto.Changeset.traverse_errors(cs, fn {msg, _} -> msg end)

        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "validation_failed", details: errors})
    end
  end

  # GET /internal/pricing-plans/default-requests
  def list_default_requests(conn, _params) do
    {:ok, requests} = Pricing.list_pending_default_requests()
    Response.ok(conn, %{object: "list", data: Enum.map(requests, &default_request_data/1)})
  end

  # GET /internal/pricing-plans/default-requests/:request_id
  def get_default_request(conn, %{"request_id" => request_id}) do
    case Pricing.get_default_request(request_id) do
      {:ok, req} -> Response.ok(conn, default_request_data(req))
      {:error, :not_found} -> conn |> put_status(:not_found) |> json(%{error: "not_found"})
    end
  end

  # POST /internal/pricing-plans/default-requests/:request_id/approve
  def approve_default_request(conn, %{"request_id" => request_id}) do
    actor = get_req_header(conn, "x-actor-code") |> List.first("system")
    opts = build_approve_opts(conn.body_params)

    case Pricing.approve_default_request(request_id, actor, opts) do
      {:ok, plan} ->
        Response.ok(conn, Map.put(plan_summary(plan), :plan_id, plan.public_id))

      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})

      {:error, :not_pending} ->
        conn |> put_status(:conflict) |> json(%{error: "not_pending"})

      {:error, :sod_violation} ->
        conn |> put_status(:unprocessable_entity) |> json(%{error: "sod_violation"})

      {:error, %Ecto.Changeset{} = cs} ->
        errors = Ecto.Changeset.traverse_errors(cs, fn {msg, _} -> msg end)

        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "validation_failed", details: errors})
    end
  end

  # POST /internal/pricing-plans/default-requests/:request_id/reject
  def reject_default_request(conn, %{"request_id" => request_id}) do
    actor = get_req_header(conn, "x-actor-code") |> List.first("system")
    reason = Map.get(conn.body_params, "reason")

    case Pricing.reject_default_request(request_id, actor, reason) do
      {:ok, req} ->
        Response.ok(conn, default_request_data(req))

      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "not_found"})

      {:error, :not_pending} ->
        conn |> put_status(:conflict) |> json(%{error: "not_pending"})

      {:error, :sod_violation} ->
        conn |> put_status(:unprocessable_entity) |> json(%{error: "sod_violation"})

      {:error, %Ecto.Changeset{} = cs} ->
        errors = Ecto.Changeset.traverse_errors(cs, fn {msg, _} -> msg end)

        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "validation_failed", details: errors})
    end
  end

  # POST /internal/pricing-plans/:plan_id/rules
  def create_rule(conn, %{"plan_id" => plan_id} = params) do
    actor = get_req_header(conn, "x-actor-code") |> List.first("system")

    with {:ok, plan} <- Pricing.get_plan(plan_id),
         {:ok, rule} <- Pricing.create_rule(plan.id, rule_attrs(params), actor) do
      conn |> put_status(:created) |> json(rule_data(rule))
    else
      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "plan_not_found"})

      {:error, %Ecto.Changeset{} = cs} ->
        errors = Ecto.Changeset.traverse_errors(cs, fn {msg, _} -> msg end)

        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "validation_failed", details: errors})
    end
  end

  # PATCH /internal/merchants/:merchant_code/pricing-plan
  def assign_plan(conn, %{"merchant_code" => merchant_code, "plan_id" => plan_id}) do
    with {:ok, merchant} <- Merchants.get_merchant(merchant_code),
         {:ok, plan} <- Pricing.assign_plan(merchant.id, plan_id) do
      Response.ok(conn, plan_summary(plan))
    else
      {:error, :plan_not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "plan_not_found"})

      {:error, _} ->
        conn |> put_status(:unprocessable_entity) |> json(%{error: "assign_failed"})
    end
  end

  # GET /internal/merchants/:merchant_code/pricing-plan
  def get_merchant_plan(conn, %{"merchant_code" => merchant_code}) do
    with {:ok, merchant} <- Merchants.get_merchant(merchant_code),
         {:ok, plan, plan_type} <- Pricing.get_merchant_plan(merchant.id) do
      data = plan_data(plan) |> Map.put(:plan_type, plan_type)
      Response.ok(conn, data)
    end
  end

  # GET /internal/pricing-plans/scheduled-default
  def get_scheduled_default(conn, _params) do
    case Pricing.get_scheduled_default_change() do
      nil ->
        Response.ok(conn, %{scheduled_default_change: nil})

      req ->
        Response.ok(conn, %{scheduled_default_change: default_request_data(req)})
    end
  end

  # GET /internal/merchants/:merchant_code/fee-invoices
  def list_fee_invoices(conn, %{"merchant_code" => merchant_code} = params) do
    limit = parse_int_opt(params["limit"])
    offset = parse_int_opt(params["offset"])

    opts =
      [limit: limit, offset: offset]
      |> Keyword.reject(fn {_, v} -> is_nil(v) end)

    with {:ok, merchant} <- Merchants.get_merchant(merchant_code),
         {:ok, invoices} <- Pricing.list_fee_invoices(merchant.id, opts) do
      Response.ok(conn, %{
        object: "list",
        data: Enum.map(invoices, &invoice_data/1)
      })
    end
  end

  # ── Private serialisers ──────────────────────────────────────────────────────

  defp plan_summary(plan) do
    %{
      id: plan.public_id,
      name: plan.name,
      version: plan.version,
      currency: plan.currency,
      fee_mode: plan.fee_mode,
      monthly_fee: plan.monthly_fee,
      effective_from: plan.effective_from,
      status: plan.status,
      is_default: plan.is_default,
      created_by: plan.created_by
    }
  end

  defp rule_attrs(params) do
    ~w[fee_kind method provider_code card_brand region amount_min amount_max
       percentage_bps fixed_amount minimum_fee maximum_fee rounding]
    |> Enum.flat_map(fn k ->
      case params[k] do
        nil -> []
        v -> [{k, v}]
      end
    end)
    |> Map.new()
  end

  defp plan_data(plan) do
    pending_req = Pricing.pending_default_request_for_plan(plan.id)
    scheduled_change = Pricing.scheduled_change_for_plan(plan.id)
    # Only count affected merchants when useful: when this plan is or could become default
    affected_count =
      if plan.is_default || pending_req || scheduled_change do
        Pricing.count_on_default_plan()
      end

    %{
      object: "pricing_plan",
      id: plan.public_id,
      name: plan.name,
      version: plan.version,
      currency: plan.currency,
      fee_mode: plan.fee_mode,
      monthly_fee: plan.monthly_fee,
      effective_from: plan.effective_from,
      effective_to: plan.effective_to,
      status: plan.status,
      is_default: plan.is_default,
      set_default_by: plan.set_default_by,
      set_default_at: plan.set_default_at,
      created_by: plan.created_by,
      activated_by: plan.activated_by,
      activated_at: plan.activated_at,
      affected_count: affected_count,
      pending_default_request:
        pending_req &&
          %{
            id: pending_req.public_id,
            requested_by: pending_req.requested_by,
            requested_at: pending_req.requested_at
          },
      scheduled_default_change:
        scheduled_change &&
          %{
            id: scheduled_change.public_id,
            scheduled_at: scheduled_change.scheduled_at,
            approved_by: scheduled_change.approved_by
          },
      rules: Enum.map(plan.rules, &rule_data/1)
    }
  end

  defp default_request_data(req) do
    %{
      id: req.public_id,
      status: req.status,
      requested_by: req.requested_by,
      approved_by: req.approved_by,
      rejection_reason: req.rejection_reason,
      requested_at: req.requested_at,
      resolved_at: req.resolved_at,
      scheduled_at: req.scheduled_at,
      applied_at: req.applied_at,
      plan_id: req.pricing_plan.public_id,
      plan_name: req.pricing_plan.name
    }
  end

  defp rule_data(rule) do
    %{
      id: rule.id,
      fee_kind: rule.fee_kind,
      specificity: rule.specificity,
      method: rule.method,
      provider_code: rule.provider_code,
      card_brand: rule.card_brand,
      region: rule.region,
      amount_min: rule.amount_min,
      amount_max: rule.amount_max,
      percentage_bps: rule.percentage_bps,
      fixed_amount: rule.fixed_amount,
      minimum_fee: rule.minimum_fee,
      maximum_fee: rule.maximum_fee,
      rounding: rule.rounding
    }
  end

  defp invoice_data(inv) do
    %{
      id: inv.public_id,
      period_start: inv.period_start,
      period_end: inv.period_end,
      currency: inv.currency,
      total_amount: inv.total_amount,
      collection_method: inv.collection_method,
      state: inv.state,
      due_at: inv.due_at,
      collected_at: inv.collected_at,
      inserted_at: inv.inserted_at
    }
  end

  defp build_approve_opts(params) do
    case parse_scheduled_at(params) do
      nil -> []
      dt -> [scheduled_at: dt]
    end
  end

  defp parse_scheduled_at(%{"scheduled_at" => raw}) when is_binary(raw) do
    case DateTime.from_iso8601(raw) do
      {:ok, dt, _} -> dt
      _ -> nil
    end
  end

  defp parse_scheduled_at(_), do: nil

  defp parse_int_opt(nil), do: nil

  defp parse_int_opt(val) do
    case Integer.parse(to_string(val)) do
      {n, ""} -> n
      _ -> nil
    end
  end
end
