defmodule YagyeCore.Pricing do
  @moduledoc false

  require Logger

  import Ecto.Query

  alias Ecto.Multi
  alias YagyeCore.Merchants.Schemas.Merchant
  alias YagyeCore.Outbox

  alias YagyeCore.Pricing.Schemas.{
    FeeRecord,
    PlatformFeeInvoice,
    PricingPlan,
    PricingPlanDefaultRequest,
    PricingRule
  }

  alias YagyeCore.Repo

  # ── Public API ───────────────────────────────────────────────────────────────

  @doc """
  Computes the platform fee for a payment.

  Resolves the merchant's pricing plan, finds the most specific matching rule
  for the given method and amount, and returns the computed fee with full
  arithmetic detail.

  `currency` must be the payment's currency (e.g. "GHS", "USD"). The fee is
  always denominated in the same currency as the payment — fees and payments
  must be in the same currency for correct settlement accounting.

  Returns `{:ok, fee_map}` or `{:error, :no_pricing_plan | :no_matching_rule}`.
  Errors are non-fatal — the caller decides whether to proceed without a fee record.
  """
  def compute_fee(merchant_id, amount, method, provider_code, currency) do
    with {:ok, plan} <- resolve_plan(merchant_id),
         {:ok, rule} <- find_rule(plan.id, method, provider_code, amount) do
      fee = apply_rule(rule, amount)

      computation = %{
        gross_amount: amount,
        method: method,
        percentage_bps: rule.percentage_bps,
        fixed_amount: rule.fixed_amount,
        raw_fee: div(amount * rule.percentage_bps, 10_000) + rule.fixed_amount,
        minimum_fee: rule.minimum_fee,
        maximum_fee: rule.maximum_fee,
        applied_fee: fee,
        rule_specificity: rule.specificity
      }

      {:ok,
       %{
         amount: fee,
         currency: currency,
         plan_id: plan.id,
         rule_id: rule.id,
         computation: computation
       }}
    end
  end

  @doc """
  Persists a fee record for a succeeded payment attempt.

  `fee_kind` must be `"psp_margin"` (native_rail) or `"orchestration_fee"` (external_psp).
  Idempotent on (source_type, source_id, party) — safe to call in a Multi.
  Returns `{:ok, fee_record}` or an Ecto error.
  """
  def record_fee(source_type, source_id, merchant_id, fee_result, mode, fee_kind \\ "psp_margin") do
    FeeRecord.record_changeset(%FeeRecord{}, %{
      source_type: source_type,
      source_id: source_id,
      merchant_id: merchant_id,
      mode: mode,
      party: "platform",
      fee_kind: fee_kind,
      amount: fee_result.amount,
      currency: fee_result.currency,
      pricing_plan_id: fee_result.plan_id,
      pricing_rule_id: fee_result.rule_id,
      computation: fee_result.computation
    })
    |> Repo.insert(
      on_conflict: :nothing,
      conflict_target: [:source_type, :source_id, :party]
    )
    |> case do
      {:ok, _} ->
        {:ok,
         Repo.get_by!(FeeRecord,
           source_type: source_type,
           source_id: source_id,
           party: "platform"
         )}

      {:error, _} = err ->
        err
    end
  end

  def get_merchant_plan(merchant_id) do
    plan_id =
      from(m in Merchant, where: m.id == ^merchant_id, select: m.pricing_plan_id)
      |> Repo.one()

    rules_q = from(r in PricingRule, where: is_nil(r.deleted_at), order_by: [desc: r.specificity])

    case plan_id do
      nil ->
        # No custom plan — resolve platform default so the merchant can see their actual rates
        case resolve_default_plan(DateTime.utc_now()) do
          {:ok, plan} -> {:ok, Repo.preload(plan, rules: rules_q), :platform_default}
          err -> err
        end

      id ->
        plan = Repo.get!(PricingPlan, id) |> Repo.preload(rules: rules_q)
        {:ok, plan, :custom}
    end
  end

  @doc """
  Returns the total uncollected orchestration fees for a merchant/mode/currency triple.

  Sums all `orchestration_fee` fee_records and subtracts the total already covered by
  existing `platform_fee_invoices` (excluding written-off ones). Used by
  `SettlementProcessorWorker` to compute the cross_net deduction on each settlement run.
  """
  def pending_orchestration_fees(merchant_id, currency, mode) do
    total_fees =
      from(fr in FeeRecord,
        where:
          fr.merchant_id == ^merchant_id and
            fr.mode == ^mode and
            fr.currency == ^currency and
            fr.fee_kind == "orchestration_fee" and
            fr.party == "platform",
        select: sum(fr.amount)
      )
      |> Repo.one()
      |> coerce_decimal()

    already_invoiced =
      from(pfi in PlatformFeeInvoice,
        where:
          pfi.merchant_id == ^merchant_id and
            pfi.mode == ^mode and
            pfi.currency == ^currency and
            pfi.state != "written_off",
        select: sum(pfi.total_amount)
      )
      |> Repo.one()
      |> coerce_decimal()

    {:ok, max(0, total_fees - already_invoiced)}
  end

  @doc """
  Inserts a cross_net platform_fee_invoice for the given merchant, linking it to
  the settlement it was deducted from. Idempotent via unique constraint on
  (merchant_id, mode, period_start, period_end).
  """
  def create_cross_net_invoice(merchant_id, mode, currency, amount, settlement_id) do
    today = Date.utc_today()

    period_start =
      from(pfi in PlatformFeeInvoice,
        where:
          pfi.merchant_id == ^merchant_id and
            pfi.mode == ^mode and
            pfi.currency == ^currency,
        order_by: [desc: pfi.period_end],
        limit: 1,
        select: pfi.period_end
      )
      |> Repo.one()
      |> case do
        nil -> today
        date -> Date.add(date, 1)
      end

    %PlatformFeeInvoice{}
    |> PlatformFeeInvoice.create_changeset(%{
      merchant_id: merchant_id,
      mode: mode,
      period_start: period_start,
      period_end: today,
      currency: currency,
      total_amount: amount,
      collection_method: "cross_net",
      settled_against_settlement_id: settlement_id
    })
    |> Repo.insert(
      on_conflict: :nothing,
      conflict_target: [:merchant_id, :mode, :period_start, :period_end]
    )
  end

  defp coerce_decimal(nil), do: 0
  defp coerce_decimal(%Decimal{} = d), do: Decimal.to_integer(d)
  defp coerce_decimal(n) when is_integer(n), do: n

  def list_fee_invoices(merchant_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 50)
    offset = Keyword.get(opts, :offset, 0)

    invoices =
      from(i in PlatformFeeInvoice,
        where: i.merchant_id == ^merchant_id,
        order_by: [desc: i.period_start],
        limit: ^limit,
        offset: ^offset
      )
      |> Repo.all()

    {:ok, invoices}
  end

  def list_fee_records(merchant_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 50)
    offset = Keyword.get(opts, :offset, 0)

    records =
      from(f in FeeRecord,
        where: f.merchant_id == ^merchant_id,
        order_by: [desc: f.inserted_at],
        limit: ^limit,
        offset: ^offset
      )
      |> Repo.all()

    {:ok, records}
  end

  def list_plans(opts \\ []) do
    limit = Keyword.get(opts, :limit, 50)
    offset = Keyword.get(opts, :offset, 0)

    plans =
      from(p in PricingPlan,
        order_by: [desc: p.inserted_at],
        limit: ^limit,
        offset: ^offset
      )
      |> Repo.all()

    {:ok, plans}
  end

  def create_plan(attrs) do
    %PricingPlan{}
    |> PricingPlan.create_changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Activates a pricing plan so it can be assigned to merchants and used in fee computation.

  Enforces SoD: the actor who activates cannot be the same as the one who created.
  Returns `{:ok, plan}` or `{:error, :not_found | :already_active | changeset}`.
  """
  def activate_plan(public_id, actor) do
    case Repo.get_by(PricingPlan, public_id: public_id) do
      nil ->
        {:error, :not_found}

      %PricingPlan{status: "active"} = plan ->
        {:ok, plan}

      plan ->
        Multi.new()
        |> Multi.update(:plan, PricingPlan.activate_changeset(plan, actor))
        |> Multi.insert(:outbox, fn %{plan: p} ->
          Outbox.build_changeset(p, "pricing_plan.activated", %{
            plan_code: p.public_id,
            activated_by: actor
          })
        end)
        |> Repo.transaction()
        |> case do
          {:ok, %{plan: p}} -> {:ok, p}
          {:error, _step, reason, _} -> {:error, reason}
        end
    end
  end

  def get_plan(public_id) do
    rules_q = from(r in PricingRule, where: is_nil(r.deleted_at), order_by: [desc: r.specificity])

    case Repo.get_by(PricingPlan, public_id: public_id) do
      nil -> {:error, :not_found}
      plan -> {:ok, Repo.preload(plan, rules: rules_q)}
    end
  end

  def delete_rule(rule_id) do
    case Repo.get(PricingRule, rule_id) do
      nil -> {:error, :not_found}
      %PricingRule{deleted_at: deleted_at} when not is_nil(deleted_at) -> {:error, :not_found}
      rule -> rule |> PricingRule.delete_changeset() |> Repo.update()
    end
  end

  def assign_plan(merchant_id, plan_public_id) do
    case Repo.get_by(PricingPlan, public_id: plan_public_id) do
      nil ->
        {:error, :plan_not_found}

      %PricingPlan{status: status} when status != "active" ->
        {:error, :plan_not_active}

      plan ->
        Repo.get!(Merchant, merchant_id)
        |> Ecto.Changeset.change(pricing_plan_id: plan.id)
        |> Repo.update()
        |> case do
          {:ok, _merchant} -> {:ok, plan}
          {:error, cs} -> {:error, cs}
        end
    end
  end

  @doc """
  Submits a maker-checker request to set a plan as the platform default.

  Creates a `pending` `PricingPlanDefaultRequest`. A different ops user must
  approve before `is_default` is flipped. The plan must be active.

  Returns `{:ok, request}` or `{:error, :not_found | :not_active | :already_pending | changeset}`.
  """
  def request_default_plan(public_id, actor) do
    case Repo.get_by(PricingPlan, public_id: public_id) do
      nil ->
        {:error, :not_found}

      %PricingPlan{status: status} when status != "active" ->
        {:error, :not_active}

      plan ->
        %PricingPlanDefaultRequest{}
        |> PricingPlanDefaultRequest.create_changeset(%{
          pricing_plan_id: plan.id,
          requested_by: actor
        })
        |> Repo.insert()
        |> case do
          {:ok, req} -> {:ok, Repo.preload(req, :pricing_plan)}
          {:error, cs} -> classify_default_request_insert_error(cs)
        end
    end
  end

  @doc """
  Approves a pending default request. Enforces SoD: actor cannot be the requester.

  opts:
    - `scheduled_at`: future `%DateTime{}` to defer the actual `is_default` flip.
      nil (default) means apply immediately.

  When immediate: atomically clears existing defaults, sets `is_default = true` on
  the plan, marks the request `approved` with `applied_at` set, and emits an Outbox event.

  When scheduled: marks the request `approved` with `scheduled_at` set but does NOT
  touch `is_default`. `PricingPlanDefaultActivationWorker` applies it when the date arrives.

  Returns `{:ok, plan}` or `{:error, :not_found | :not_pending | :sod_violation | changeset}`.
  """
  def approve_default_request(request_public_id, actor, opts \\ []) do
    scheduled_at = Keyword.get(opts, :scheduled_at)
    immediate? = is_nil(scheduled_at) || DateTime.compare(scheduled_at, DateTime.utc_now()) != :gt

    case Repo.get_by(PricingPlanDefaultRequest, public_id: request_public_id)
         |> maybe_preload(:pricing_plan) do
      nil ->
        {:error, :not_found}

      %PricingPlanDefaultRequest{status: status} when status != "pending" ->
        {:error, :not_pending}

      %PricingPlanDefaultRequest{requested_by: same} when same == actor ->
        {:error, :sod_violation}

      req ->
        if immediate? do
          apply_default_immediately(req, actor)
        else
          schedule_default_request(req, actor, scheduled_at)
        end
    end
  end

  defp apply_default_immediately(req, actor) do
    plan = req.pricing_plan

    Multi.new()
    |> Multi.update_all(
      :clear_defaults,
      from(p in PricingPlan, where: p.is_default == true and p.id != ^plan.id),
      set: [is_default: false]
    )
    |> Multi.update(:plan, PricingPlan.set_default_changeset(plan, actor))
    |> Multi.update(:request, PricingPlanDefaultRequest.approve_changeset(req, actor))
    |> Multi.insert(:outbox, fn %{plan: p} ->
      Outbox.build_changeset(p, "pricing_plan.default_applied", %{
        plan_code: p.public_id,
        applied_by: actor
      })
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{plan: p}} -> {:ok, p}
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  defp schedule_default_request(req, actor, scheduled_at) do
    plan = req.pricing_plan

    Multi.new()
    |> Multi.update(
      :request,
      PricingPlanDefaultRequest.approve_changeset(req, actor, scheduled_at: scheduled_at)
    )
    |> Repo.transaction()
    |> case do
      {:ok, _} -> {:ok, plan}
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  defp classify_default_request_insert_error(%Ecto.Changeset{errors: errors} = cs) do
    if Keyword.has_key?(errors, :pricing_plan_id) do
      {:error, :already_pending}
    else
      {:error, cs}
    end
  end

  @doc """
  Applies all approved default requests whose `scheduled_at` has passed.
  Called by `PricingPlanDefaultActivationWorker` hourly.
  """
  def apply_scheduled_defaults do
    now = DateTime.utc_now()

    requests =
      from(r in PricingPlanDefaultRequest,
        where: r.status == "approved" and is_nil(r.applied_at) and r.scheduled_at <= ^now,
        preload: :pricing_plan
      )
      |> Repo.all()

    Enum.each(requests, fn req ->
      plan = req.pricing_plan

      Multi.new()
      |> Multi.update_all(
        :clear_defaults,
        from(p in PricingPlan, where: p.is_default == true and p.id != ^plan.id),
        set: [is_default: false]
      )
      |> Multi.update(:plan, PricingPlan.set_default_changeset(plan, req.approved_by))
      |> Multi.update(:request, PricingPlanDefaultRequest.apply_changeset(req))
      |> Multi.insert(:outbox, fn %{plan: p} ->
        Outbox.build_changeset(p, "pricing_plan.default_applied", %{
          plan_code: p.public_id,
          applied_by: req.approved_by,
          scheduled: true
        })
      end)
      |> Repo.transaction()
      |> case do
        {:ok, _} ->
          Logger.info(
            "Scheduled default applied: plan=#{plan.public_id} request=#{req.public_id}"
          )

        {:error, step, reason, _} ->
          Logger.error(
            "Failed to apply scheduled default: request=#{req.public_id} step=#{step} reason=#{inspect(reason)}"
          )
      end
    end)

    :ok
  end

  @doc "Count of merchants without a custom pricing plan (they use the platform default)."
  def count_on_default_plan do
    from(m in Merchant, where: is_nil(m.pricing_plan_id))
    |> Repo.aggregate(:count)
  end

  @doc "Returns the approved-but-not-yet-applied default change, if any."
  def get_scheduled_default_change do
    from(r in PricingPlanDefaultRequest,
      where: r.status == "approved" and is_nil(r.applied_at),
      order_by: [asc: r.resolved_at],
      limit: 1,
      preload: :pricing_plan
    )
    |> Repo.one()
  end

  @doc """
  Rejects a pending default request. Enforces SoD: actor cannot be the requester.

  Returns `{:ok, request}` or `{:error, :not_found | :not_pending | :sod_violation | changeset}`.
  """
  def reject_default_request(request_public_id, actor, reason \\ nil) do
    case Repo.get_by(PricingPlanDefaultRequest, public_id: request_public_id)
         |> maybe_preload(:pricing_plan) do
      nil ->
        {:error, :not_found}

      %PricingPlanDefaultRequest{status: status} when status != "pending" ->
        {:error, :not_pending}

      %PricingPlanDefaultRequest{requested_by: same} when same == actor ->
        {:error, :sod_violation}

      req ->
        req
        |> PricingPlanDefaultRequest.reject_changeset(actor, reason)
        |> Repo.update()
        |> case do
          {:ok, updated} -> {:ok, Repo.preload(updated, :pricing_plan)}
          {:error, cs} -> {:error, cs}
        end
    end
  end

  @doc "Returns all in-flight default requests: pending approval OR approved but not yet applied."
  def list_pending_default_requests do
    requests =
      from(r in PricingPlanDefaultRequest,
        where: r.status == "pending" or (r.status == "approved" and is_nil(r.applied_at)),
        order_by: [asc: r.requested_at],
        preload: :pricing_plan
      )
      |> Repo.all()

    {:ok, requests}
  end

  def get_default_request(public_id) do
    case Repo.get_by(PricingPlanDefaultRequest, public_id: public_id) do
      nil -> {:error, :not_found}
      req -> {:ok, Repo.preload(req, :pricing_plan)}
    end
  end

  def pending_default_request_for_plan(plan_id) do
    Repo.get_by(PricingPlanDefaultRequest, pricing_plan_id: plan_id, status: "pending")
  end

  def scheduled_change_for_plan(plan_id) do
    from(r in PricingPlanDefaultRequest,
      where: r.pricing_plan_id == ^plan_id and r.status == "approved" and is_nil(r.applied_at),
      limit: 1
    )
    |> Repo.one()
  end

  def create_rule(plan_id, attrs, actor) do
    str_attrs = Map.new(attrs, fn {k, v} -> {to_string(k), v} end)
    merged = Map.merge(str_attrs, %{"plan_id" => plan_id, "created_by" => actor})

    %PricingRule{}
    |> PricingRule.create_changeset(merged)
    |> Repo.insert()
  end

  def approve_rule(%PricingRule{} = rule, actor) do
    rule
    |> PricingRule.approve_changeset(actor)
    |> Repo.update()
  end

  def initiate_write_off_invoice(%PlatformFeeInvoice{} = invoice, actor) do
    invoice
    |> PlatformFeeInvoice.initiate_write_off_changeset(actor)
    |> Repo.update()
  end

  def approve_write_off_invoice(%PlatformFeeInvoice{} = invoice, actor) do
    invoice
    |> PlatformFeeInvoice.approve_write_off_changeset(actor)
    |> Repo.update()
  end

  @doc """
  Reverses the PSP margin fee for a refund.

  Finds the original fee for the payment attempt, computes a proportional
  reversal amount (refund_amount / payment_amount × original_fee), and inserts
  a new fee_record with fee_kind "psp_margin_reversal". Idempotent: if a
  reversal already exists for this refund_id it is a no-op.

  Non-fatal by design — callers should log and continue if this returns an error.
  """
  def reverse_fee(payment_attempt_id, merchant_id, refund_id, refund_amount) do
    with {:ok, original} <- find_fee_for_attempt(payment_attempt_id),
         false <- already_reversed?(refund_id) do
      attempt_amount = get_in(original.computation, ["gross_amount"]) || 0
      reversal_amount = compute_reversal_amount(refund_amount, attempt_amount, original.amount)

      %FeeRecord{}
      |> FeeRecord.reversal_changeset(%{
        source_type: "refund",
        source_id: refund_id,
        merchant_id: merchant_id,
        mode: original.mode,
        party: original.party,
        amount: reversal_amount,
        currency: original.currency,
        computation: %{
          original_fee: original.amount,
          refund_amount: refund_amount,
          attempt_amount: attempt_amount,
          reversal_amount: reversal_amount
        },
        reversal_of_id: original.id
      })
      |> Repo.insert()
    else
      {:error, :no_fee_record} -> {:ok, :no_fee_to_reverse}
      true -> {:ok, :already_reversed}
      err -> err
    end
  end

  @doc """
  Aggregates fee revenue by period for ops reporting.

  Returns net fee revenue (original fees minus reversals), grouped by month.
  """
  def fee_revenue_summary(opts \\ []) do
    merchant_id = Keyword.get(opts, :merchant_id)
    from_date = Keyword.get(opts, :from_date)
    to_date = Keyword.get(opts, :to_date)

    q =
      from(f in FeeRecord,
        where: f.party == "platform",
        select: %{
          fee_kind: f.fee_kind,
          currency: f.currency,
          total_amount: sum(f.amount),
          count: count(f.id)
        },
        group_by: [f.fee_kind, f.currency]
      )

    q = if merchant_id, do: where(q, [f], f.merchant_id == ^merchant_id), else: q
    q = if from_date, do: where(q, [f], f.inserted_at >= ^from_date), else: q
    q = if to_date, do: where(q, [f], f.inserted_at <= ^to_date), else: q

    rows = Repo.all(q)

    gross = rows |> Enum.filter(&(&1.fee_kind == "psp_margin")) |> Enum.sum_by(& &1.total_amount)

    reversals =
      rows
      |> Enum.filter(&(&1.fee_kind == "psp_margin_reversal"))
      |> Enum.sum_by(& &1.total_amount)

    {:ok,
     %{
       gross_fee_revenue: gross,
       total_reversals: reversals,
       net_fee_revenue: gross - reversals,
       breakdown: rows
     }}
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp resolve_plan(merchant_id) do
    now = DateTime.utc_now()

    plan_id =
      from(m in Merchant,
        where: m.id == ^merchant_id,
        select: m.pricing_plan_id
      )
      |> Repo.one()

    case plan_id do
      nil ->
        resolve_default_plan(now)

      id ->
        plan =
          from(p in PricingPlan,
            where: p.id == ^id,
            where: p.status in ["active", "archived"],
            where: p.effective_from <= ^now,
            where: is_nil(p.effective_to) or p.effective_to > ^now
          )
          |> Repo.one()

        case plan do
          nil -> resolve_default_plan(now)
          p -> {:ok, p}
        end
    end
  end

  defp resolve_default_plan(now) do
    plan =
      from(p in PricingPlan,
        where: p.is_default == true,
        where: p.status == "active",
        where: p.effective_from <= ^now,
        where: is_nil(p.effective_to) or p.effective_to > ^now,
        limit: 1
      )
      |> Repo.one()

    case plan do
      nil -> {:error, :no_pricing_plan}
      p -> {:ok, p}
    end
  end

  defp find_rule(plan_id, method, provider_code, amount) do
    rule =
      from(r in PricingRule,
        where: r.plan_id == ^plan_id,
        where: is_nil(r.deleted_at),
        where: is_nil(r.method) or r.method == ^(method || ""),
        where: is_nil(r.provider_code) or r.provider_code == ^(provider_code || ""),
        where: is_nil(r.amount_min) or r.amount_min <= ^amount,
        where: is_nil(r.amount_max) or r.amount_max >= ^amount,
        order_by: [desc: r.specificity],
        limit: 1
      )
      |> Repo.one()

    case rule do
      nil -> {:error, :no_matching_rule}
      r -> {:ok, r}
    end
  end

  defp apply_rule(rule, amount) do
    raw = div(amount * rule.percentage_bps, 10_000) + rule.fixed_amount
    raw = if rule.minimum_fee, do: max(raw, rule.minimum_fee), else: raw
    if rule.maximum_fee, do: min(raw, rule.maximum_fee), else: raw
  end

  defp find_fee_for_attempt(payment_attempt_id) do
    case Repo.get_by(FeeRecord,
           source_type: "payment_attempt",
           source_id: payment_attempt_id,
           party: "platform"
         ) do
      nil -> {:error, :no_fee_record}
      fee -> {:ok, fee}
    end
  end

  defp already_reversed?(refund_id) do
    Repo.exists?(
      from(f in FeeRecord,
        where:
          f.source_type == "refund" and f.source_id == ^refund_id and
            f.fee_kind == "psp_margin_reversal"
      )
    )
  end

  defp compute_reversal_amount(refund_amount, attempt_amount, original_fee)
       when attempt_amount > 0 do
    div(refund_amount * original_fee, attempt_amount)
  end

  defp compute_reversal_amount(_refund_amount, _attempt_amount, original_fee), do: original_fee

  defp maybe_preload(nil, _), do: nil
  defp maybe_preload(struct, assoc), do: Repo.preload(struct, assoc)
end
