"""POST /score/customer_churn — customer churn risk endpoint.

Rule-based scoring (v1). An ONNX model trained on labelled lapsed-customer
data will replace this once yagye_data produces a customer churn training
pipeline. The rule logic mirrors the SQL clv_trend / is_lapsed signals that
CustomerBehaviourWorker already computes, so the score is consistent with
what the portal displays.
"""

from fastapi import APIRouter

from yagye_scoring.dependencies import Registry
from yagye_scoring.features.customer_behaviour import get_customer_behaviour_features
from yagye_scoring.schemas.customer_churn import CustomerChurnRequest, CustomerChurnResponse
from yagye_scoring.shared.logging import get_logger

router = APIRouter(tags=["scoring"])
logger = get_logger(__name__)

_MODEL_VERSION = "rule_based_v1"


def _rule_score(features: dict, feature_source: str) -> tuple[float, str]:
    if feature_source == "static_fallback":
        return 0.50, "medium"

    clv_trend = features.get("clv_trend", "new")
    is_lapsed = features.get("is_lapsed", False)
    total = features.get("payment_count_total", 0)

    if is_lapsed or clv_trend == "declining":
        days = features.get("days_since_last_payment", 0) or 0
        score = min(0.65 + (days - 60) * 0.002, 0.90) if days > 60 else 0.65
        return round(score, 4), "high"

    if clv_trend == "new" and total <= 1:
        return 0.45, "medium"

    if clv_trend == "stable":
        return 0.20, "low"

    if clv_trend == "growing":
        return 0.10, "low"

    return 0.50, "medium"


@router.post("/score/customer_churn", response_model=CustomerChurnResponse)
async def score_customer_churn(
    req: CustomerChurnRequest, registry: Registry
) -> CustomerChurnResponse:
    features, feature_source = await get_customer_behaviour_features(
        req.customer_id, registry.feature_client
    )

    churn_score, churn_risk = _rule_score(features, feature_source)

    logger.info(
        "customer_churn.scored",
        customer_id=req.customer_id,
        churn_score=churn_score,
        churn_risk=churn_risk,
        model_version=_MODEL_VERSION,
        feature_source=feature_source,
    )

    return CustomerChurnResponse(
        customer_id=req.customer_id,
        churn_score=churn_score,
        churn_risk=churn_risk,
        model_version=_MODEL_VERSION,
        feature_source=feature_source,
    )
