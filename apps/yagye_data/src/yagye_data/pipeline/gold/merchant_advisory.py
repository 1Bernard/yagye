"""Gold ETL: merchant_advisory mart.

Produces a weekly per-merchant performance digest with an LLM-generated
business insight. Integrates into the daily gold ETL and is idempotent —
re-running overwrites the partition for the last completed Mon–Sun week.

Output: gold/merchant_advisory/dt=YYYY-MM-DD/part.parquet
        (dt = Sunday that closes the week)

PII contract: NO raw MSISDNs, customer names or card data ever reach the
LLM. Only aggregated metrics (totals, rates, percentages, timing) appear
in the prompt. Customer signals use `customer_msisdn_hash` as an opaque
identifier — only counts are exposed upstream.
"""

from __future__ import annotations

from collections.abc import Callable
from datetime import UTC, date, datetime, timedelta
from pathlib import Path
from typing import Any

import duckdb
import pyarrow as pa
import pyarrow.parquet as pq

from yagye_data.config import settings
from yagye_data.shared.duckdb_client import get_connection
from yagye_data.shared.logging import get_logger
from yagye_data.shared.s3_client import s3_uri

logger = get_logger(__name__)

# Thresholds — merchants below either threshold are skipped this week.
# Keep in sync with MerchantAdvisory#enough_live_weeks? in the portal model.
_MIN_PAYMENTS: int = 5     # payments in the current week
_MIN_LIVE_WEEKS: int = 2   # distinct ISO weeks with activity (90-day window)

_VALID_PAYMENT_MODES: frozenset[str] = frozenset({"live", "test", "sandbox"})

_DAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

_SCHEMA = pa.schema([
    pa.field("merchant_id",              pa.string()),
    pa.field("merchant_code",            pa.string()),
    pa.field("week_start",               pa.date32()),
    pa.field("week_end",                 pa.date32()),
    pa.field("total_revenue_minor",      pa.int64()),
    pa.field("payment_count",            pa.int64()),
    pa.field("success_count",            pa.int64()),
    pa.field("failed_count",             pa.int64()),
    pa.field("success_rate",             pa.float64()),
    pa.field("prev_revenue_minor",       pa.int64()),
    pa.field("prev_payment_count",       pa.int64()),
    pa.field("revenue_delta_pct",        pa.float64()),
    pa.field("payment_delta_pct",        pa.float64()),
    pa.field("peak_hour_of_week",        pa.int64()),
    pa.field("peak_day_of_week",         pa.int64()),
    pa.field("peak_hour_of_day",         pa.int64()),
    pa.field("mtn_share",                pa.float64()),
    pa.field("airteltigo_share",         pa.float64()),
    pa.field("new_customer_count",       pa.int64()),
    pa.field("returning_customer_count", pa.int64()),
    pa.field("lapsed_customer_count",    pa.int64()),
    pa.field("completed_live_weeks",     pa.int64()),
    pa.field("peak_day_name",            pa.string()),
    pa.field("peak_hour_label",          pa.string()),
    pa.field("insight_text",             pa.string()),
    pa.field("insight_generated_at",     pa.string()),
    pa.field("dt",                       pa.string()),
])


def _last_full_week(reference: datetime) -> tuple[date, date]:
    """Return (week_start, week_end) for the last completed Mon–Sun ISO week."""
    # isoweekday: Mon=1 … Sun=7; last Sunday was exactly isoweekday() days ago.
    week_end = (reference - timedelta(days=reference.isoweekday())).date()
    return week_end - timedelta(days=6), week_end


def _build_prompt(row: dict[str, Any]) -> str:
    """Build the LLM prompt from aggregated stats only — no PII crosses this boundary."""
    revenue_ghs = (row.get("total_revenue_minor") or 0) / 100
    prev_revenue_ghs = (row.get("prev_revenue_minor") or 0) / 100
    return (
        "You are a business intelligence assistant for Yagye, a mobile money payment platform in Ghana.\n"
        "Write 2–3 sentences of weekly performance insight for a merchant.\n"
        "Tone: warm, direct — like a knowledgeable business partner, not a data analyst. No AI disclaimers.\n"
        "Focus on the single most actionable or encouraging observation. Do not start with 'This week'.\n\n"
        f"Week: {row['week_start']} to {row['week_end']}\n"
        f"Revenue: GHS {revenue_ghs:,.2f} ({row.get('revenue_delta_pct') or 0:+.1f}% vs last week,"
        f" prev: GHS {prev_revenue_ghs:,.2f})\n"
        f"Payments: {row.get('payment_count') or 0}"
        f" ({row.get('payment_delta_pct') or 0:+.1f}% vs last week)\n"
        f"Success rate: {(row.get('success_rate') or 0) * 100:.1f}%\n"
        f"Peak day/time: {row.get('peak_day_name') or 'unknown'}, around {row.get('peak_hour_label') or 'unknown'}\n"
        f"MTN MoMo share: {(row.get('mtn_share') or 0) * 100:.0f}%\n"
        f"AirtelTigo share: {(row.get('airteltigo_share') or 0) * 100:.0f}%\n"
        f"New customers this week: {row.get('new_customer_count') or 0}\n"
        f"Returning customers: {row.get('returning_customer_count') or 0}\n"
        f"Lapsed regulars (2+ prior purchases, absent this week): {row.get('lapsed_customer_count') or 0}\n"
        f"Weeks on Yagye (live): {row.get('completed_live_weeks') or 0}\n\n"
        "Respond with only the insight text — no labels, no JSON, no prefix."
    )


def _default_llm(prompt: str) -> str:
    import anthropic  # local import — avoids import-time cost when llm_fn is mocked in tests

    client = anthropic.Anthropic(api_key=settings.anthropic_api_key)
    msg = client.messages.create(
        model="claude-haiku-5-5",
        max_tokens=256,
        messages=[{"role": "user", "content": prompt}],
    )
    block = msg.content[0]
    return block.text.strip() if hasattr(block, "text") else ""


def _merchant_code_map(con: duckdb.DuckDBPyConnection, silver_bucket: str) -> dict[str, str]:
    """Return {merchant_id_str: merchant_code} from the silver merchants mart.

    Falls back to an empty dict if the mart doesn't exist yet — callers use
    merchant_id as the fallback identifier when no mapping is found.
    """
    merchants_glob = s3_uri(silver_bucket, "merchants/dt=*/part.parquet")
    try:
        rows = con.execute(
            f"SELECT DISTINCT merchant_id::VARCHAR, merchant_code "
            f"FROM read_parquet('{merchants_glob}') "
            f"WHERE merchant_code IS NOT NULL"
        ).fetchall()
        return {r[0]: r[1] for r in rows}
    except Exception:
        return {}


def _sync_to_portal_db(rows: list[dict[str, Any]], week_end: date) -> None:
    """Upsert advisory rows into the portal's merchant_advisories table."""
    portal_db_url = settings.portal_database_url
    if not portal_db_url:
        logger.info("gold.merchant_advisory.db_sync_skipped", reason="portal_database_url_not_set")
        return

    try:
        import psycopg  # local import — optional dep
    except ImportError:
        logger.warning("gold.merchant_advisory.db_sync_skipped", reason="psycopg_not_installed")
        return

    sql = """
        INSERT INTO merchant_advisories (
            merchant_code, week_start, week_end,
            total_revenue_minor, payment_count, success_count, failed_count, success_rate,
            prev_revenue_minor, prev_payment_count, revenue_delta_pct, payment_delta_pct,
            peak_day_name, peak_hour_label, mtn_share, airteltigo_share,
            new_customer_count, returning_customer_count, lapsed_customer_count,
            completed_live_weeks, insight_text, insight_generated_at,
            created_at, updated_at
        ) VALUES (
            %(merchant_code)s, %(week_start)s, %(week_end)s,
            %(total_revenue_minor)s, %(payment_count)s, %(success_count)s,
            %(failed_count)s, %(success_rate)s,
            %(prev_revenue_minor)s, %(prev_payment_count)s,
            %(revenue_delta_pct)s, %(payment_delta_pct)s,
            %(peak_day_name)s, %(peak_hour_label)s, %(mtn_share)s, %(airteltigo_share)s,
            %(new_customer_count)s, %(returning_customer_count)s, %(lapsed_customer_count)s,
            %(completed_live_weeks)s, %(insight_text)s, %(insight_generated_at)s,
            NOW(), NOW()
        )
        ON CONFLICT (merchant_code, week_end) DO UPDATE SET
            week_start               = EXCLUDED.week_start,
            total_revenue_minor      = EXCLUDED.total_revenue_minor,
            payment_count            = EXCLUDED.payment_count,
            success_count            = EXCLUDED.success_count,
            failed_count             = EXCLUDED.failed_count,
            success_rate             = EXCLUDED.success_rate,
            prev_revenue_minor       = EXCLUDED.prev_revenue_minor,
            prev_payment_count       = EXCLUDED.prev_payment_count,
            revenue_delta_pct        = EXCLUDED.revenue_delta_pct,
            payment_delta_pct        = EXCLUDED.payment_delta_pct,
            peak_day_name            = EXCLUDED.peak_day_name,
            peak_hour_label          = EXCLUDED.peak_hour_label,
            mtn_share                = EXCLUDED.mtn_share,
            airteltigo_share         = EXCLUDED.airteltigo_share,
            new_customer_count       = EXCLUDED.new_customer_count,
            returning_customer_count = EXCLUDED.returning_customer_count,
            lapsed_customer_count    = EXCLUDED.lapsed_customer_count,
            completed_live_weeks     = EXCLUDED.completed_live_weeks,
            insight_text             = EXCLUDED.insight_text,
            insight_generated_at     = EXCLUDED.insight_generated_at,
            updated_at               = NOW()
    """

    try:
        with psycopg.connect(portal_db_url) as conn:
            with conn.cursor() as cur:
                for row in rows:
                    cur.execute(sql, {
                        "merchant_code":            row["merchant_code"],
                        "week_start":               row["week_start"],
                        "week_end":                 row["week_end"],
                        "total_revenue_minor":      row["total_revenue_minor"],
                        "payment_count":            row["payment_count"],
                        "success_count":            row["success_count"],
                        "failed_count":             row["failed_count"],
                        "success_rate":             row["success_rate"],
                        "prev_revenue_minor":       row["prev_revenue_minor"],
                        "prev_payment_count":       row["prev_payment_count"],
                        "revenue_delta_pct":        row.get("revenue_delta_pct"),
                        "payment_delta_pct":        row.get("payment_delta_pct"),
                        "peak_day_name":            row["peak_day_name"],
                        "peak_hour_label":          row["peak_hour_label"],
                        "mtn_share":                row["mtn_share"],
                        "airteltigo_share":         row["airteltigo_share"],
                        "new_customer_count":       row["new_customer_count"],
                        "returning_customer_count": row["returning_customer_count"],
                        "lapsed_customer_count":    row["lapsed_customer_count"],
                        "completed_live_weeks":     row["completed_live_weeks"],
                        "insight_text":             row["insight_text"],
                        "insight_generated_at":     row["insight_generated_at"],
                    })
        logger.info(
            "gold.merchant_advisory.db_sync_done",
            week_end=str(week_end),
            rows=len(rows),
        )
    except Exception as exc:
        logger.warning(
            "gold.merchant_advisory.db_sync_error",
            week_end=str(week_end),
            error=str(exc),
        )


def run(
    window_end: datetime,
    *,
    con: duckdb.DuckDBPyConnection | None = None,
    llm_fn: Callable[[str], str] | None = None,
    payment_mode: str = "live",
) -> None:
    """Run the merchant advisory gold ETL.

    Args:
        window_end: Reference timestamp; the last completed Mon–Sun week
            relative to this point is aggregated.
        payment_mode: Which payment mode to aggregate. Defaults to ``'live'``
            for production. Pass ``'test'`` to exercise the pipeline against
            simulator data during development.
    """
    if payment_mode not in _VALID_PAYMENT_MODES:
        raise ValueError(f"Invalid payment_mode: {payment_mode!r}")

    if not settings.anthropic_api_key:
        logger.info("gold.merchant_advisory.skipped", reason="anthropic_api_key_not_set")
        return

    week_start, week_end = _last_full_week(window_end)
    llm = llm_fn if llm_fn is not None else _default_llm
    con = con if con is not None else get_connection()

    logger.info(
        "gold.merchant_advisory.start",
        week_start=str(week_start),
        week_end=str(week_end),
        payment_mode=payment_mode,
    )


    silver_glob = s3_uri(settings.silver_bucket, "payments/dt=*/part.parquet")
    try:
        file_count = (con.execute(f"SELECT COUNT(*) FROM glob('{silver_glob}')").fetchone() or (0,))[0]
    except Exception:
        file_count = 0

    if file_count == 0:
        logger.info("gold.merchant_advisory.done", week_end=str(week_end), rows=0, reason="no_silver_data")
        return

    merchant_map = _merchant_code_map(con, settings.silver_bucket)

    prev_week_start = week_start - timedelta(days=7)
    prev_week_end   = week_start - timedelta(days=1)
    lookback_start  = week_end   - timedelta(days=90)
    four_weeks_ago  = week_start - timedelta(days=28)

    sql = f"""
        WITH silver AS (
            SELECT *
            FROM read_parquet('{silver_glob}')
            WHERE mode = $payment_mode
              AND occurred_at::DATE >= DATE '{lookback_start}'
        ),

        -- Current week: revenue, volume, success rate, peak hour-of-week, network split
        cur AS (
            SELECT
                merchant_id,
                SUM(CASE WHEN event_type = 'payment.succeeded' THEN amount_minor ELSE 0 END)
                    AS total_revenue_minor,
                COUNT(*)
                    AS payment_count,
                SUM(CASE WHEN event_type = 'payment.succeeded' THEN 1 ELSE 0 END)
                    AS success_count,
                SUM(CASE WHEN event_type IN ('payment.failed', 'payment.indeterminate') THEN 1 ELSE 0 END)
                    AS failed_count,
                ROUND(
                    SUM(CASE WHEN event_type = 'payment.succeeded' THEN 1.0 ELSE 0.0 END)
                    / NULLIF(COUNT(*), 0), 4
                )   AS success_rate,
                -- isodow: Mon=1 … Sun=7; convert to 0-indexed then ×24 + hour → 0-167
                mode(
                    (EXTRACT(isodow FROM occurred_at::TIMESTAMPTZ)::INT - 1) * 24
                    + EXTRACT(hour  FROM occurred_at::TIMESTAMPTZ)::INT
                )   AS peak_hour_of_week,
                ROUND(
                    SUM(CASE WHEN network = 'MTN' THEN 1.0 ELSE 0.0 END)
                    / NULLIF(COUNT(*), 0), 4
                )   AS mtn_share,
                ROUND(
                    SUM(CASE WHEN network IN ('Airtel', 'AirtelTigo', 'Tigo') THEN 1.0 ELSE 0.0 END)
                    / NULLIF(COUNT(*), 0), 4
                )   AS airteltigo_share
            FROM silver
            WHERE occurred_at::DATE >= DATE '{week_start}'
              AND occurred_at::DATE <= DATE '{week_end}'
            GROUP BY merchant_id
        ),

        -- Prior week: for week-over-week deltas
        prev AS (
            SELECT
                merchant_id,
                SUM(CASE WHEN event_type = 'payment.succeeded' THEN amount_minor ELSE 0 END)
                    AS prev_revenue_minor,
                COUNT(*) AS prev_payment_count
            FROM silver
            WHERE occurred_at::DATE >= DATE '{prev_week_start}'
              AND occurred_at::DATE <= DATE '{prev_week_end}'
            GROUP BY merchant_id
        ),

        -- Customer cohort signals (hashed MSISDNs only — counts only leave this query)
        prior_cust AS (
            SELECT DISTINCT merchant_id, customer_msisdn_hash
            FROM silver
            WHERE occurred_at::DATE <  DATE '{week_start}'
              AND customer_msisdn_hash IS NOT NULL
        ),
        cur_cust AS (
            SELECT DISTINCT merchant_id, customer_msisdn_hash
            FROM silver
            WHERE occurred_at::DATE >= DATE '{week_start}'
              AND occurred_at::DATE <= DATE '{week_end}'
              AND customer_msisdn_hash IS NOT NULL
        ),
        new_cust AS (
            SELECT cc.merchant_id, COUNT(*) AS new_customer_count
            FROM cur_cust cc
            LEFT JOIN prior_cust pc
              ON cc.merchant_id = pc.merchant_id
             AND cc.customer_msisdn_hash = pc.customer_msisdn_hash
            WHERE pc.customer_msisdn_hash IS NULL
            GROUP BY cc.merchant_id
        ),
        ret_cust AS (
            SELECT cc.merchant_id, COUNT(*) AS returning_customer_count
            FROM cur_cust cc
            JOIN prior_cust pc
              ON cc.merchant_id = pc.merchant_id
             AND cc.customer_msisdn_hash = pc.customer_msisdn_hash
            GROUP BY cc.merchant_id
        ),

        -- Lapsed: customers with ≥2 purchases in the prior 4 weeks, absent this week
        regulars_prior AS (
            SELECT merchant_id, customer_msisdn_hash
            FROM silver
            WHERE occurred_at::DATE >= DATE '{four_weeks_ago}'
              AND occurred_at::DATE <  DATE '{week_start}'
              AND customer_msisdn_hash IS NOT NULL
            GROUP BY merchant_id, customer_msisdn_hash
            HAVING COUNT(*) >= 2
        ),
        lapsed AS (
            SELECT rp.merchant_id, COUNT(*) AS lapsed_customer_count
            FROM regulars_prior rp
            LEFT JOIN cur_cust cc
              ON rp.merchant_id = cc.merchant_id
             AND rp.customer_msisdn_hash = cc.customer_msisdn_hash
            WHERE cc.customer_msisdn_hash IS NULL
            GROUP BY rp.merchant_id
        ),

        -- Completed live ISO weeks within the 90-day lookback window
        live_weeks AS (
            SELECT
                merchant_id,
                COUNT(DISTINCT DATE_TRUNC('week', occurred_at::DATE)) AS completed_live_weeks
            FROM silver
            WHERE occurred_at::DATE <= DATE '{week_end}'
            GROUP BY merchant_id
        )

        SELECT
            cur.merchant_id,
            cur.total_revenue_minor,
            cur.payment_count,
            cur.success_count,
            cur.failed_count,
            cur.success_rate,
            COALESCE(prev.prev_revenue_minor,          0) AS prev_revenue_minor,
            COALESCE(prev.prev_payment_count,          0) AS prev_payment_count,
            ROUND(
                (cur.total_revenue_minor - COALESCE(prev.prev_revenue_minor, 0)) * 100.0
                / NULLIF(COALESCE(prev.prev_revenue_minor, 0), 0), 1
            )                                             AS revenue_delta_pct,
            ROUND(
                (cur.payment_count - COALESCE(prev.prev_payment_count, 0)) * 100.0
                / NULLIF(COALESCE(prev.prev_payment_count, 0), 0), 1
            )                                             AS payment_delta_pct,
            cur.peak_hour_of_week,
            cur.peak_hour_of_week / 24                   AS peak_day_of_week,
            cur.peak_hour_of_week % 24                   AS peak_hour_of_day,
            cur.mtn_share,
            cur.airteltigo_share,
            COALESCE(new_cust.new_customer_count,       0) AS new_customer_count,
            COALESCE(ret_cust.returning_customer_count, 0) AS returning_customer_count,
            COALESCE(lapsed.lapsed_customer_count,      0) AS lapsed_customer_count,
            COALESCE(lw.completed_live_weeks,           0) AS completed_live_weeks
        FROM cur
        LEFT JOIN prev     ON cur.merchant_id = prev.merchant_id
        LEFT JOIN new_cust ON cur.merchant_id = new_cust.merchant_id
        LEFT JOIN ret_cust ON cur.merchant_id = ret_cust.merchant_id
        LEFT JOIN lapsed   ON cur.merchant_id = lapsed.merchant_id
        LEFT JOIN live_weeks lw ON cur.merchant_id = lw.merchant_id
        WHERE cur.payment_count >= {_MIN_PAYMENTS}
          AND COALESCE(lw.completed_live_weeks, 0) >= {_MIN_LIVE_WEEKS}
    """

    result = con.execute(sql, {"payment_mode": payment_mode})
    columns = [col[0] for col in result.description]
    raw_rows = [dict(zip(columns, row)) for row in result.fetchall()]

    if not raw_rows:
        logger.info(
            "gold.merchant_advisory.done",
            week_end=str(week_end),
            rows=0,
            reason="no_eligible_merchants",
        )
        return

    generated_at = datetime.now(UTC).isoformat()
    enriched: list[dict[str, Any]] = []

    for r in raw_rows:
        peak_dow = int(r.get("peak_day_of_week") or 0)
        peak_hod = int(r.get("peak_hour_of_day") or 0)
        r["week_start"] = week_start
        r["week_end"] = week_end
        r["peak_day_name"] = _DAYS[peak_dow] if 0 <= peak_dow <= 6 else "unknown"
        h = peak_hod % 12 or 12
        r["peak_hour_label"] = f"{h}{'am' if peak_hod < 12 else 'pm'}"

        try:
            insight = llm(_build_prompt(r))
        except Exception as exc:
            logger.warning(
                "gold.merchant_advisory.llm_error",
                merchant_id=r["merchant_id"],
                error=str(exc),
            )
            insight = ""

        merchant_id_str = str(r["merchant_id"])
        merchant_code   = merchant_map.get(merchant_id_str, merchant_id_str)

        enriched.append({
            "merchant_id":              merchant_id_str,
            "merchant_code":            merchant_code,
            "week_start":               week_start,
            "week_end":                 week_end,
            "total_revenue_minor":      int(r.get("total_revenue_minor") or 0),
            "payment_count":            int(r.get("payment_count") or 0),
            "success_count":            int(r.get("success_count") or 0),
            "failed_count":             int(r.get("failed_count") or 0),
            "success_rate":             float(r.get("success_rate") or 0.0),
            "prev_revenue_minor":       int(r.get("prev_revenue_minor") or 0),
            "prev_payment_count":       int(r.get("prev_payment_count") or 0),
            "revenue_delta_pct":        float(r["revenue_delta_pct"]) if r.get("revenue_delta_pct") is not None else None,
            "payment_delta_pct":        float(r["payment_delta_pct"]) if r.get("payment_delta_pct") is not None else None,
            "peak_hour_of_week":        int(r.get("peak_hour_of_week") or 0),
            "peak_day_of_week":         int(r.get("peak_day_of_week") or 0),
            "peak_hour_of_day":         int(r.get("peak_hour_of_day") or 0),
            "mtn_share":                float(r.get("mtn_share") or 0.0),
            "airteltigo_share":         float(r.get("airteltigo_share") or 0.0),
            "new_customer_count":       int(r.get("new_customer_count") or 0),
            "returning_customer_count": int(r.get("returning_customer_count") or 0),
            "lapsed_customer_count":    int(r.get("lapsed_customer_count") or 0),
            "completed_live_weeks":     int(r.get("completed_live_weeks") or 0),
            "peak_day_name":            r["peak_day_name"],
            "peak_hour_label":          r["peak_hour_label"],
            "insight_text":             insight,
            "insight_generated_at":     generated_at,
            "dt":                       str(week_end),
        })
        logger.info(
            "gold.merchant_advisory.insight_generated",
            merchant_id=r["merchant_id"],
            week_end=str(week_end),
        )

    out = s3_uri(settings.gold_bucket, f"merchant_advisory/dt={week_end}/part.parquet")
    if out.startswith("/"):
        Path(out).parent.mkdir(parents=True, exist_ok=True)

    pq.write_table(
        pa.Table.from_pylist(enriched, schema=_SCHEMA),
        out,
        compression="zstd",
        row_group_size=10_000,
    )

    _sync_to_portal_db(enriched, week_end)
    logger.info("gold.merchant_advisory.done", week_end=str(week_end), rows=len(enriched))
