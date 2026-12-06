"""Unit tests for Gold merchant_advisory mart.

Uses the tmp_lake / duckdb_con fixtures from conftest.py.
The LLM is always replaced with a stub so no network calls are made.
"""

import uuid
from datetime import UTC, datetime, timedelta, date
from pathlib import Path

import pyarrow.parquet as pq
import pytest

from yagye_data.pipeline.gold import merchant_advisory
from yagye_data.pipeline.gold.merchant_advisory import _last_full_week, _build_prompt

# ── Reference window that makes the fixture dates predictable ─────────────────
# Oct 22 2026 is a Thursday  →  last full week: Oct 12 (Mon) – Oct 18 (Sun)
_REF = datetime(2026, 10, 22, 12, 0, 0, tzinfo=UTC)
_WEEK_START = date(2026, 10, 12)
_WEEK_END   = date(2026, 10, 18)
_PREV_START = date(2026, 10, 5)
_PREV_END   = date(2026, 10, 11)

_MERCHANT = str(uuid.uuid4())
_MOCK_INSIGHT = "Great week — keep up the momentum."


def _stub_llm(prompt: str) -> str:
    return _MOCK_INSIGHT


# ── Silver fixture helpers ─────────────────────────────────────────────────────

def _row(
    *,
    merchant_id: str = _MERCHANT,
    event_type: str = "payment.succeeded",
    amount_minor: int = 10_000,
    network: str = "MTN",
    mode: str = "live",
    day: date,
    hour: int = 11,
    msisdn_hash: str | None = None,
) -> dict:
    ts = datetime(day.year, day.month, day.day, hour, 0, 0, tzinfo=UTC)
    return {
        "event_id":            str(uuid.uuid4()),
        "event_type":          event_type,
        "occurred_at":         ts.isoformat(),
        "merchant_id":         merchant_id,
        "payment_id":          str(uuid.uuid4()),
        "amount_minor":        amount_minor,
        "currency":            "GHS",
        "method":              "mobile_money",
        "provider_code":       "mtn_momo_gh",
        "latency_ms":          300,
        "network":             network,
        "mode":                mode,
        "customer_msisdn_hash": msisdn_hash,
        "raw_payload":         "{}",
        "dt":                  str(day),
    }


def _write(tmp_lake: Path, rows: list[dict], dt: date) -> None:
    import pyarrow as pa
    import pyarrow.parquet as pq

    out = tmp_lake / "silver" / "payments" / f"dt={dt}" / "part.parquet"
    out.parent.mkdir(parents=True, exist_ok=True)
    pq.write_table(pa.Table.from_pylist(rows), out)


def _advisory_path(tmp_lake: Path) -> Path:
    return tmp_lake / "gold" / "merchant_advisory" / f"dt={_WEEK_END}" / "part.parquet"


# ── _last_full_week ────────────────────────────────────────────────────────────

def test_last_full_week_thursday() -> None:
    ws, we = _last_full_week(_REF)
    assert ws == _WEEK_START
    assert we == _WEEK_END


def test_last_full_week_monday() -> None:
    # Monday Oct 19 — last full week is Oct 12–18
    ref = datetime(2026, 10, 19, 0, 30, tzinfo=UTC)
    ws, we = _last_full_week(ref)
    assert we == date(2026, 10, 18)
    assert ws == date(2026, 10, 12)


def test_last_full_week_sunday() -> None:
    # Sunday Oct 25 — last full week is Oct 12–18 (this Sunday hasn't ended yet)
    ref = datetime(2026, 10, 25, 23, 59, tzinfo=UTC)
    ws, we = _last_full_week(ref)
    assert we == date(2026, 10, 18)
    assert ws == date(2026, 10, 12)


# ── _build_prompt PII guard ────────────────────────────────────────────────────

def test_build_prompt_contains_no_msisdn() -> None:
    row: dict = {
        "week_start": _WEEK_START,
        "week_end": _WEEK_END,
        "total_revenue_minor": 1_000_00,
        "prev_revenue_minor": 800_00,
        "payment_count": 50,
        "prev_payment_count": 40,
        "success_rate": 0.98,
        "revenue_delta_pct": 25.0,
        "payment_delta_pct": 25.0,
        "peak_day_name": "Friday",
        "peak_hour_label": "11am",
        "mtn_share": 0.82,
        "airteltigo_share": 0.18,
        "new_customer_count": 5,
        "returning_customer_count": 30,
        "lapsed_customer_count": 2,
        "completed_live_weeks": 4,
    }
    prompt = _build_prompt(row)
    # Prompt must contain only aggregated numbers, never raw MSISDN-like strings
    assert "024" not in prompt
    assert "055" not in prompt
    assert "GHS" in prompt
    assert "Friday" in prompt
    assert "11am" in prompt


# ── run() — happy path ────────────────────────────────────────────────────────

def test_run_produces_parquet_with_insight(
    tmp_lake: Path,
    duckdb_con,  # type: ignore[no-untyped-def]
) -> None:
    # Two weeks of live payments for one merchant — satisfies both thresholds
    prev_rows = [
        _row(day=_PREV_START + timedelta(days=i), msisdn_hash=f"hash_{i:03d}")
        for i in range(8)
    ]
    cur_rows = [
        _row(day=_WEEK_START + timedelta(days=i % 6), hour=11, msisdn_hash=f"hash_{i:03d}")
        for i in range(10)
    ]
    # One new customer not in prior week
    cur_rows.append(_row(day=_WEEK_START, hour=10, msisdn_hash="hash_new"))
    # One failed payment
    cur_rows.append(
        _row(day=_WEEK_START, hour=9, event_type="payment.failed", msisdn_hash="hash_fail")
    )

    _write(tmp_lake, prev_rows, _PREV_START)
    _write(tmp_lake, cur_rows, _WEEK_START)

    merchant_advisory.run(_REF - timedelta(hours=1), _REF, con=duckdb_con, llm_fn=_stub_llm)

    path = _advisory_path(tmp_lake)
    assert path.exists(), "Advisory Parquet was not written"

    tbl = pq.read_table(path)
    assert tbl.num_rows == 1
    row = tbl.to_pylist()[0]

    assert row["merchant_id"] == _MERCHANT
    assert row["week_start"] == _WEEK_START
    assert row["week_end"]   == _WEEK_END
    assert row["insight_text"] == _MOCK_INSIGHT
    assert row["payment_count"] >= 10
    assert row["success_count"] >= 10
    assert row["completed_live_weeks"] >= 2
    assert row["dt"] == str(_WEEK_END)


def test_run_week_on_week_deltas(
    tmp_lake: Path,
    duckdb_con,  # type: ignore[no-untyped-def]
) -> None:
    prev_rows = [_row(day=_PREV_START, amount_minor=5_000) for _ in range(8)]
    cur_rows  = [_row(day=_WEEK_START, amount_minor=10_000) for _ in range(10)]
    _write(tmp_lake, prev_rows, _PREV_START)
    _write(tmp_lake, cur_rows, _WEEK_START)

    merchant_advisory.run(_REF - timedelta(hours=1), _REF, con=duckdb_con, llm_fn=_stub_llm)

    tbl = pq.read_table(_advisory_path(tmp_lake))
    row = tbl.to_pylist()[0]

    assert row["prev_payment_count"] == 8
    assert row["payment_count"]      == 10
    # Revenue doubled (5k × 8 = 40k → 10k × 10 = 100k): delta = 150%
    assert row["revenue_delta_pct"] == pytest.approx(150.0, abs=0.5)
    assert row["payment_delta_pct"] == pytest.approx(25.0,  abs=0.5)


def test_run_customer_cohort_counts(
    tmp_lake: Path,
    duckdb_con,  # type: ignore[no-untyped-def]
) -> None:
    # 3 prior customers (hash_a, hash_b, hash_c)
    prev_rows = [
        _row(day=_PREV_START, msisdn_hash="hash_a"),
        _row(day=_PREV_START, msisdn_hash="hash_b"),
        _row(day=_PREV_START, msisdn_hash="hash_c"),
        # extra payments to satisfy MIN_PAYMENTS in prev week (not needed for advisory calc,
        # but we still need enough in cur week)
    ]
    # Current week: hash_a + hash_b return, hash_c lapsed, hash_new is new
    cur_rows = [
        _row(day=_WEEK_START, msisdn_hash="hash_a"),
        _row(day=_WEEK_START, msisdn_hash="hash_b"),
        _row(day=_WEEK_START, msisdn_hash="hash_new"),
        # pad to MIN_PAYMENTS
        *[_row(day=_WEEK_START + timedelta(days=1)) for _ in range(7)],
    ]
    _write(tmp_lake, prev_rows, _PREV_START)
    _write(tmp_lake, cur_rows, _WEEK_START)

    merchant_advisory.run(_REF - timedelta(hours=1), _REF, con=duckdb_con, llm_fn=_stub_llm)

    tbl = pq.read_table(_advisory_path(tmp_lake))
    row = tbl.to_pylist()[0]
    assert row["new_customer_count"]       == 1   # hash_new
    assert row["returning_customer_count"] == 2   # hash_a, hash_b


# ── run() — skip conditions ───────────────────────────────────────────────────

def test_run_skips_merchant_below_min_payments(
    tmp_lake: Path,
    duckdb_con,  # type: ignore[no-untyped-def]
) -> None:
    prev_rows = [_row(day=_PREV_START) for _ in range(8)]
    # Only 3 payments this week — below MIN_PAYMENTS=5
    cur_rows = [_row(day=_WEEK_START) for _ in range(3)]
    _write(tmp_lake, prev_rows, _PREV_START)
    _write(tmp_lake, cur_rows, _WEEK_START)

    merchant_advisory.run(_REF - timedelta(hours=1), _REF, con=duckdb_con, llm_fn=_stub_llm)

    assert not _advisory_path(tmp_lake).exists()


def test_run_skips_merchant_below_min_live_weeks(
    tmp_lake: Path,
    duckdb_con,  # type: ignore[no-untyped-def]
) -> None:
    # Only current week — no prior week data → completed_live_weeks = 1
    cur_rows = [_row(day=_WEEK_START) for _ in range(10)]
    _write(tmp_lake, cur_rows, _WEEK_START)

    merchant_advisory.run(_REF - timedelta(hours=1), _REF, con=duckdb_con, llm_fn=_stub_llm)

    assert not _advisory_path(tmp_lake).exists()


def test_run_skips_sandbox_payments(
    tmp_lake: Path,
    duckdb_con,  # type: ignore[no-untyped-def]
) -> None:
    prev_rows = [_row(day=_PREV_START, mode="sandbox") for _ in range(8)]
    cur_rows  = [_row(day=_WEEK_START, mode="sandbox") for _ in range(10)]
    _write(tmp_lake, prev_rows, _PREV_START)
    _write(tmp_lake, cur_rows, _WEEK_START)

    merchant_advisory.run(_REF - timedelta(hours=1), _REF, con=duckdb_con, llm_fn=_stub_llm)

    assert not _advisory_path(tmp_lake).exists()


def test_run_test_mode_produces_advisory(
    tmp_lake: Path,
    duckdb_con,  # type: ignore[no-untyped-def]
) -> None:
    """payment_mode='test' aggregates test payments instead of live ones."""
    prev_rows = [_row(day=_PREV_START, mode="test") for _ in range(8)]
    cur_rows  = [_row(day=_WEEK_START, mode="test") for _ in range(10)]
    _write(tmp_lake, prev_rows, _PREV_START)
    _write(tmp_lake, cur_rows, _WEEK_START)

    merchant_advisory.run(
        _REF - timedelta(hours=1), _REF,
        con=duckdb_con, llm_fn=_stub_llm,
        payment_mode="test",
    )

    path = _advisory_path(tmp_lake)
    assert path.exists(), "Advisory Parquet was not written for test mode"
    row = pq.read_table(path).to_pylist()[0]
    assert row["payment_count"] == 10
    assert row["insight_text"] == _MOCK_INSIGHT


def test_run_test_mode_ignores_live_payments(
    tmp_lake: Path,
    duckdb_con,  # type: ignore[no-untyped-def]
) -> None:
    """Live payments must not appear when payment_mode='test'."""
    prev_rows = [_row(day=_PREV_START, mode="live") for _ in range(8)]
    cur_rows  = [_row(day=_WEEK_START, mode="live") for _ in range(10)]
    _write(tmp_lake, prev_rows, _PREV_START)
    _write(tmp_lake, cur_rows, _WEEK_START)

    merchant_advisory.run(
        _REF - timedelta(hours=1), _REF,
        con=duckdb_con, llm_fn=_stub_llm,
        payment_mode="test",
    )

    assert not _advisory_path(tmp_lake).exists()


def test_run_skips_when_no_silver_data(
    tmp_lake: Path,
    duckdb_con,  # type: ignore[no-untyped-def]
) -> None:
    merchant_advisory.run(_REF - timedelta(hours=1), _REF, con=duckdb_con, llm_fn=_stub_llm)
    assert not _advisory_path(tmp_lake).exists()


def test_run_skips_when_api_key_absent(
    tmp_lake: Path,
    duckdb_con,  # type: ignore[no-untyped-def]
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    import yagye_data.pipeline.gold.merchant_advisory as mod
    import yagye_data.config as config_mod

    no_key_settings = config_mod.Settings(
        bronze_bucket=str(tmp_lake / "raw"),
        silver_bucket=str(tmp_lake / "silver"),
        gold_bucket=str(tmp_lake / "gold"),
        ml_models_bucket=str(tmp_lake / "models"),
        anthropic_api_key="",
    )
    monkeypatch.setattr(mod, "settings", no_key_settings)

    cur_rows = [_row(day=_WEEK_START) for _ in range(10)]
    _write(tmp_lake, cur_rows, _WEEK_START)

    merchant_advisory.run(_REF - timedelta(hours=1), _REF, con=duckdb_con, llm_fn=_stub_llm)
    assert not _advisory_path(tmp_lake).exists()


# ── run() — LLM failure resilience ───────────────────────────────────────────

def test_run_writes_empty_insight_on_llm_error(
    tmp_lake: Path,
    duckdb_con,  # type: ignore[no-untyped-def]
) -> None:
    def _failing_llm(prompt: str) -> str:
        raise RuntimeError("quota exceeded")

    prev_rows = [_row(day=_PREV_START) for _ in range(8)]
    cur_rows  = [_row(day=_WEEK_START) for _ in range(10)]
    _write(tmp_lake, prev_rows, _PREV_START)
    _write(tmp_lake, cur_rows, _WEEK_START)

    merchant_advisory.run(_REF - timedelta(hours=1), _REF, con=duckdb_con, llm_fn=_failing_llm)

    # Row is still written — empty insight is better than a missing row
    path = _advisory_path(tmp_lake)
    assert path.exists()
    row = pq.read_table(path).to_pylist()[0]
    assert row["insight_text"] == ""
    assert row["payment_count"] >= 10
