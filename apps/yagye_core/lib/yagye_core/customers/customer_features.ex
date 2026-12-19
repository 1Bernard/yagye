defmodule YagyeCore.CustomerFeatures do
  @moduledoc """
  Computes and stores per-customer behavioural features derived from payments,
  invoices, and checkout sessions. Features are written to the customer_features
  table and exposed via the internal API for merchant-facing analytics.

  Feature family:
    - Recency / frequency: payment counts over 30d/90d/lifetime, days since last
    - Method preference: preferred payment rail
    - Invoice intelligence: response rate, avg days from issue_date → paid_at
    - Checkout friction: avg sessions opened before each successful payment
    - Segment signals: is_lapsed, clv_trend
  """

  require Logger

  import Ecto.Query

  alias YagyeCore.Customers.Schemas.{Customer, CustomerFeature}
  alias YagyeCore.Repo
  alias YagyeCore.Risk.ScoringClient

  @redis_prefix "yagye:features:customer_behaviour"
  @redis_ttl 86_400

  # ── Public API ──────────────────────────────────────────────────────────────

  @doc "Fetch the stored feature row for a customer, or nil if not yet computed."
  def get_features(customer_id) do
    Repo.get_by(CustomerFeature, customer_id: customer_id)
  end

  @doc """
  Compute and upsert behavioural features for a single customer.

  Returns `{:ok, feature}` on success, `{:error, reason}` otherwise.
  Safe to call concurrently — the upsert is ON CONFLICT DO UPDATE.
  """
  def compute_and_store(customer_id) do
    with {:ok, raw} <- run_computation(customer_id),
         {:ok, feature} <- upsert(customer_id, raw) do
      write_to_redis(customer_id, feature)
      {churn_score, churn_risk} = fetch_churn_score(customer_id)
      update_churn(feature, churn_score, churn_risk)
    end
  end

  @doc """
  Enqueue recomputation for every customer of a merchant who has had activity
  in the last 90 days. Called by the nightly cron job.
  """
  def list_active_customer_ids(merchant_id) do
    cutoff = DateTime.add(DateTime.utc_now(), -90, :day)

    from(c in Customer,
      where: c.merchant_id == ^merchant_id,
      join: p in assoc(c, :payments),
      where: p.state == "succeeded" and p.inserted_at >= ^cutoff,
      distinct: true,
      select: c.id
    )
    |> Repo.all()
  end

  # ── Computation ─────────────────────────────────────────────────────────────

  defp run_computation(customer_id) do
    sql = """
    WITH succeeded AS (
      SELECT method, inserted_at
      FROM payments
      WHERE customer_id = $1 AND state = 'succeeded'
    ),
    counts AS (
      SELECT
        COUNT(*)                                                            AS total_count,
        COUNT(*) FILTER (WHERE inserted_at >= NOW() - INTERVAL '30 days') AS count_30d,
        COUNT(*) FILTER (WHERE inserted_at >= NOW() - INTERVAL '90 days') AS count_90d,
        MIN(inserted_at)                                                   AS first_at,
        MAX(inserted_at)                                                   AS last_at,
        EXTRACT(DAY FROM NOW() - MAX(inserted_at))::INT                   AS days_since
      FROM succeeded
    ),
    top_method AS (
      SELECT method
      FROM succeeded
      GROUP BY method
      ORDER BY COUNT(*) DESC
      LIMIT 1
    ),
    invoice_stats AS (
      SELECT
        COUNT(*)                                                                 AS inv_total,
        COUNT(*) FILTER (WHERE state IN ('paid', 'partially_paid'))              AS inv_paid,
        ROUND(
          COUNT(*) FILTER (WHERE state IN ('paid', 'partially_paid'))::DECIMAL
          / NULLIF(COUNT(*), 0), 4
        )                                                                        AS inv_response_rate,
        ROUND(
          AVG(EXTRACT(EPOCH FROM (paid_at - issue_date::TIMESTAMPTZ)) / 86400.0)
            FILTER (WHERE paid_at IS NOT NULL), 2
        )                                                                        AS avg_payment_days
      FROM invoices
      WHERE customer_id = $1
    ),
    session_stats AS (
      SELECT
        COUNT(cs.id)                                                             AS total_sessions,
        COUNT(cs.id) FILTER (WHERE cs.state = 'completed')                      AS completed_sessions
      FROM checkout_sessions cs
      JOIN invoices inv ON inv.payment_link_id = cs.payment_link_id
      WHERE inv.customer_id = $1
    )
    SELECT
      c.total_count,
      c.count_30d,
      c.count_90d,
      c.first_at,
      c.last_at,
      c.days_since,
      m.method AS preferred_method,
      i.inv_total,
      i.inv_paid,
      i.inv_response_rate,
      i.avg_payment_days,
      CASE
        WHEN ss.completed_sessions > 0
          THEN ROUND(ss.total_sessions::DECIMAL / ss.completed_sessions, 2)
        ELSE NULL
      END AS avg_sessions,
      -- Lapsed: silent 60+ days with ≥2 lifetime payments
      (c.total_count >= 2 AND COALESCE(c.days_since, 0) >= 60)             AS is_lapsed,
      CASE
        WHEN c.total_count <= 1 THEN 'new'
        WHEN c.count_90d = 0   THEN 'new'
        WHEN c.count_30d::FLOAT / NULLIF(c.count_90d, 0) > 0.45 THEN 'growing'
        WHEN c.count_30d::FLOAT / NULLIF(c.count_90d, 0) >= 0.25 THEN 'stable'
        ELSE 'declining'
      END AS clv_trend
    FROM counts c
    CROSS JOIN (SELECT COALESCE((SELECT method FROM top_method), NULL) AS method) m
    CROSS JOIN invoice_stats i
    CROSS JOIN session_stats ss
    """

    binary_id = Ecto.UUID.dump!(customer_id)

    case Repo.query(sql, [binary_id]) do
      {:ok, %{rows: [row], columns: cols}} ->
        {:ok, Enum.zip(cols, row) |> Map.new()}

      {:ok, %{rows: []}} ->
        {:ok, %{}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp upsert(customer_id, raw) do
    attrs = %{
      customer_id: customer_id,
      payment_count_30d: int(raw["count_30d"]),
      payment_count_90d: int(raw["count_90d"]),
      payment_count_total: int(raw["total_count"]),
      first_payment_at: parse_ts(raw["first_at"]),
      last_payment_at: parse_ts(raw["last_at"]),
      days_since_last_payment: int(raw["days_since"]),
      preferred_method: raw["preferred_method"],
      invoice_count: int(raw["inv_total"]),
      invoice_paid_count: int(raw["inv_paid"]),
      invoice_response_rate: decimal(raw["inv_response_rate"]),
      avg_invoice_payment_days: decimal(raw["avg_payment_days"]),
      avg_sessions_per_payment: decimal(raw["avg_sessions"]),
      is_lapsed: raw["is_lapsed"] == true,
      clv_trend: raw["clv_trend"] || "new",
      computed_at: DateTime.utc_now()
    }

    %CustomerFeature{}
    |> CustomerFeature.upsert_changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace_all_except, [:id, :inserted_at]},
      conflict_target: :customer_id
    )
  end

  # ── Redis ────────────────────────────────────────────────────────────────────

  defp write_to_redis(customer_id, feature) do
    key = "#{@redis_prefix}:#{customer_id}"

    payload = %{
      payment_count_30d: feature.payment_count_30d,
      payment_count_90d: feature.payment_count_90d,
      payment_count_total: feature.payment_count_total,
      days_since_last_payment: feature.days_since_last_payment,
      preferred_method: feature.preferred_method,
      invoice_count: feature.invoice_count,
      invoice_response_rate: to_float_safe(feature.invoice_response_rate),
      avg_invoice_payment_days: to_float_safe(feature.avg_invoice_payment_days),
      avg_sessions_per_payment: to_float_safe(feature.avg_sessions_per_payment),
      is_lapsed: feature.is_lapsed,
      clv_trend: feature.clv_trend,
      updated_at: DateTime.utc_now() |> DateTime.to_iso8601()
    }

    case Jason.encode(payload) do
      {:ok, json} ->
        case Redix.command(:yagye_redix, ["SETEX", key, to_string(@redis_ttl), json]) do
          {:ok, _} ->
            :ok

          {:error, reason} ->
            Logger.error("customer_behaviour.redis_error", reason: inspect(reason))
        end

      {:error, reason} ->
        Logger.error("customer_behaviour.encode_error", reason: inspect(reason))
    end
  end

  defp fetch_churn_score(customer_id) do
    case ScoringClient.post_raw("/score/customer_churn", %{customer_id: customer_id}) do
      {:ok, %{churn_score: score, churn_risk: risk}} ->
        {score, risk}

      {:ok, resp} ->
        score = Map.get(resp, :churn_score) || Map.get(resp, "churn_score")
        risk = Map.get(resp, :churn_risk) || Map.get(resp, "churn_risk")
        {score, risk}

      {:error, :scoring_unavailable} ->
        Logger.info("customer_behaviour.churn_score_unavailable", customer_id: customer_id)
        {nil, nil}
    end
  rescue
    e ->
      Logger.error("customer_behaviour.churn_score_error", reason: inspect(e))
      {nil, nil}
  end

  defp update_churn(feature, nil, nil), do: {:ok, feature}

  defp update_churn(feature, churn_score, churn_risk) do
    feature
    |> CustomerFeature.upsert_changeset(%{
      churn_score: churn_score,
      churn_risk: churn_risk,
      computed_at: feature.computed_at,
      customer_id: feature.customer_id
    })
    |> Repo.insert(
      on_conflict: {:replace, [:churn_score, :churn_risk]},
      conflict_target: :customer_id
    )
  end

  # ── Helpers ─────────────────────────────────────────────────────────────────

  defp int(nil), do: 0
  defp int(v) when is_integer(v), do: v
  defp int(v), do: Decimal.to_integer(v)

  defp decimal(nil), do: nil
  defp decimal(%Decimal{} = d), do: d
  defp decimal(v), do: Decimal.new(to_string(v))

  defp parse_ts(nil), do: nil
  defp parse_ts(%NaiveDateTime{} = ndt), do: DateTime.from_naive!(ndt, "Etc/UTC")
  defp parse_ts(%DateTime{} = dt), do: dt

  defp to_float_safe(nil), do: nil
  defp to_float_safe(%Decimal{} = d), do: Decimal.to_float(d)
  defp to_float_safe(v), do: v
end
