"""Customer risk feature fetching.

Redis key schema (written by Gold ETL — risk_features_hourly):
  yagye:features:customer:{customer_msisdn_hash}
  → {
      "attempt_count_1h": int,
      "fail_count_1h": int,
      "distinct_merchants_1h": int,
      "amount_total_1h": int,
      "updated_at": ISO8601 string
    }
"""

from __future__ import annotations

from typing import Any

from yagye_scoring.features.base import FeatureClient, FeatureResult, FeatureSource
from yagye_scoring.features.provider_health import _check_staleness

_STATIC_DEFAULTS: dict[str, Any] = {
    "customer_attempt_count_1h": 0.0,
    "customer_fail_count_1h": 0.0,
    "customer_distinct_merchants_1h": 1.0,
    "customer_amount_total_1h": 0.0,
    "attempt_count_1h": 0.0,
    "fail_count_1h": 0.0,
    "txn_count_24h": 0.0,
    "failure_rate": 0.0,
    "distinct_merchant_count": 1.0,
}


def _safe_float(val: Any, default: float = 0.0) -> float:
    if val is None:
        return default
    try:
        return float(val)
    except (TypeError, ValueError):
        return default


async def get_customer_features(
    customer_msisdn_hash: str, client: FeatureClient
) -> FeatureResult:
    key = f"yagye:features:customer:{customer_msisdn_hash}"
    data = await client.get_json(key)

    if data is None:
        return _STATIC_DEFAULTS.copy(), "static_fallback"

    source: FeatureSource = _check_staleness(data)

    attempt_1h = _safe_float(data.get("attempt_count_1h"), 0.0)
    fail_1h = _safe_float(data.get("fail_count_1h"), 0.0)
    distinct_merchants = _safe_float(
        data.get("distinct_merchants_1h", data.get("distinct_merchant_count")), 1.0
    )
    amount_1h = _safe_float(data.get("amount_total_1h"), 0.0)
    txn_24h = _safe_float(data.get("txn_count_24h"), attempt_1h)
    fail_rate = _safe_float(
        data.get("failure_rate"),
        (fail_1h / attempt_1h) if attempt_1h > 0 else 0.0,
    )

    return {
        "customer_attempt_count_1h": attempt_1h,
        "customer_fail_count_1h": fail_1h,
        "customer_distinct_merchants_1h": distinct_merchants,
        "customer_amount_total_1h": amount_1h,
        "attempt_count_1h": attempt_1h,
        "fail_count_1h": fail_1h,
        "txn_count_24h": txn_24h,
        "failure_rate": fail_rate,
        "distinct_merchant_count": distinct_merchants,
    }, source
