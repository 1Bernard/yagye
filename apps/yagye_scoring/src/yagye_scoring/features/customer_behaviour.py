"""Customer behavioural feature fetching.

Redis key schema (written by CustomerBehaviourWorker via Oban cron):
  yagye:features:customer_behaviour:{customer_id}
  → {
      "payment_count_30d": int,
      "payment_count_90d": int,
      "payment_count_total": int,
      "days_since_last_payment": int | None,
      "preferred_method": str | None,
      "invoice_count": int,
      "invoice_response_rate": float | None,
      "avg_invoice_payment_days": float | None,
      "avg_sessions_per_payment": float | None,
      "is_lapsed": bool,
      "clv_trend": "new" | "growing" | "stable" | "declining",
      "updated_at": ISO8601 string
    }
"""

from __future__ import annotations

from typing import Any

from yagye_scoring.features.base import FeatureClient, FeatureResult
from yagye_scoring.features.provider_health import _check_staleness

_STATIC_DEFAULTS: dict[str, Any] = {
    "payment_count_30d": 0,
    "payment_count_90d": 0,
    "payment_count_total": 0,
    "days_since_last_payment": 999,
    "preferred_method": None,
    "invoice_count": 0,
    "invoice_response_rate": 0.0,
    "avg_invoice_payment_days": None,
    "avg_sessions_per_payment": None,
    "is_lapsed": False,
    "clv_trend": "new",
}


def _safe_int(val: Any, default: int = 0) -> int:
    if val is None:
        return default
    try:
        return int(val)
    except (TypeError, ValueError):
        return default


def _safe_float(val: Any, default: float | None = None) -> float | None:
    if val is None:
        return default
    try:
        return float(val)
    except (TypeError, ValueError):
        return default


async def get_customer_behaviour_features(
    customer_id: str, client: FeatureClient
) -> FeatureResult:
    key = f"yagye:features:customer_behaviour:{customer_id}"
    data = await client.get_json(key)

    if data is None:
        return _STATIC_DEFAULTS.copy(), "static_fallback"

    source = _check_staleness(data)

    return {
        "payment_count_30d": _safe_int(data.get("payment_count_30d"), 0),
        "payment_count_90d": _safe_int(data.get("payment_count_90d"), 0),
        "payment_count_total": _safe_int(data.get("payment_count_total"), 0),
        "days_since_last_payment": _safe_int(data.get("days_since_last_payment"), 999),
        "preferred_method": data.get("preferred_method"),
        "invoice_count": _safe_int(data.get("invoice_count"), 0),
        "invoice_response_rate": _safe_float(data.get("invoice_response_rate"), 0.0),
        "avg_invoice_payment_days": _safe_float(data.get("avg_invoice_payment_days")),
        "avg_sessions_per_payment": _safe_float(data.get("avg_sessions_per_payment")),
        "is_lapsed": bool(data.get("is_lapsed", False)),
        "clv_trend": data.get("clv_trend", "new"),
    }, source
