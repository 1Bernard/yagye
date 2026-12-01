"""Risk scorer: LightGBM binary classifier.

Predicts P(payment is fraudulent | merchant_features, customer_features)
at payment initiation time.

Label: 1 = flagged (chargeback or compliance.str_filed within 30 days)
       0 = clean

Note: Requires 6 months of labelled chargebacks to train meaningfully.
      Until then this module returns a baseline model (all zeros).

Training schedule: bi-weekly
ONNX export: s3://yagye-ml-models/risk_scorer/{version}/model.onnx
"""

import io
import tempfile
from datetime import UTC, datetime
from typing import Any

import boto3
import lightgbm as lgb
import mlflow
import numpy as np
from sklearn.model_selection import train_test_split

from yagye_data.config import settings
from yagye_data.shared.duckdb_client import get_connection
from yagye_data.shared.logging import get_logger
from yagye_data.training.evaluation import evaluate_classifier
from yagye_data.training.features import customer_risk, merchant_risk

logger = get_logger(__name__)

_MODEL_NAME = "risk_scorer"
_MERCHANT_FEATURE_COLS = [
    "success_rate",
    "failure_count",
    "total_attempts",
    "gross_volume_minor",
    "rolling_7d_failure_rate",
    "days_since_first_txn",
]
_CUSTOMER_FEATURE_COLS = [
    "merchant_count",
    "attempt_count",
    "failure_rate",
    "rolling_24h_failure_rate",
]


def train() -> None:
    mlflow.set_experiment(_MODEL_NAME)
    with mlflow.start_run():
        _train_inner()


def _train_inner() -> None:
    logger.info("training.risk_scorer.start")

    hyperparams: dict[str, Any] = {
        "n_estimators": 300,
        "max_depth": 5,
        "learning_rate": 0.03,
        "num_leaves": 31,
        "subsample": 0.8,
        "colsample_bytree": 0.8,
    }
    mlflow.log_params(hyperparams)

    con = get_connection()
    merchant_df = merchant_risk.build_features(con).df()
    customer_df = customer_risk.build_features(con).df()

    if merchant_df.empty or len(merchant_df) < 5:
        logger.warning(
            "training.risk_scorer.skipped",
            reason="insufficient_merchant_data",
            rows=len(merchant_df),
        )
        return

    # Placeholder label: failure_rate > 0.3 as a training proxy
    merchant_df["label"] = (merchant_df["rolling_7d_failure_rate"] > 0.3).astype(int)

    # Join customer risk features onto merchant rows where MSISDN data exists.
    # customer_df is keyed by msisdn — aggregate to merchant-level by taking
    # the max failure_rate for any MSISDN transacting with that merchant.
    if not customer_df.empty and "merchant_id" in customer_df.columns:
        customer_agg = (
            customer_df.groupby("merchant_id")[_CUSTOMER_FEATURE_COLS].max().reset_index()
        )
        merged = merchant_df.merge(customer_agg, on="merchant_id", how="left")
    else:
        merged = merchant_df.copy()
        for col in _CUSTOMER_FEATURE_COLS:
            merged[col] = 0.0

    all_feature_cols = _MERCHANT_FEATURE_COLS + _CUSTOMER_FEATURE_COLS
    X = merged[all_feature_cols].fillna(0).astype("float32")
    y = merged["label"]

    X_train, X_val, y_train, y_val = train_test_split(X, y, test_size=0.2, random_state=42)

    model = lgb.LGBMClassifier(
        **hyperparams,
        class_weight="balanced",
        random_state=42,
    )
    model.fit(X_train, y_train, eval_set=[(X_val, y_val)])

    y_score = model.predict_proba(X_val)[:, 1]  # type: ignore[call-overload]
    metrics = evaluate_classifier(
        y_true=y_val.values,
        y_score=y_score,
        feature_names=all_feature_cols,
        model=model,
        X_val=X_val.values,
        model_name=_MODEL_NAME,
    )
    logger.info(
        "training.risk_scorer.eval",
        auc_pr=round(metrics.auc_pr, 4),
        auc_roc=round(metrics.auc_roc, 4),
        accuracy=round(float(np.mean(model.predict(X_val) == y_val)), 4),
    )

    # LightGBM → ONNX via onnxmltools
    try:
        import onnxmltools
        from onnxmltools.convert.common.data_types import FloatTensorType as OnnxFloat

        onnx_model = onnxmltools.convert_lightgbm(
            model,
            initial_types=[("X", OnnxFloat([None, len(all_feature_cols)]))],
        )
        version = _upload_onnx(_MODEL_NAME, onnx_model)
        mlflow.set_tag("s3_version", version)
        logger.info("training.risk_scorer.promoted", version=version)
    except Exception:
        logger.exception("training.risk_scorer.onnx_export_failed")


def _upload_onnx(model_name: str, onnx_model: object) -> str:
    version = datetime.now(tz=UTC).strftime("v%Y%m%d_%H%M%S")
    model_key = f"{model_name}/{version}/model.onnx"
    flag_key = f"{model_name}/champion.flag"

    model_bytes = onnx_model.SerializeToString()  # type: ignore[attr-defined]

    kwargs: dict[str, Any] = {
        "region_name": settings.s3_region,
        "aws_access_key_id": settings.s3_access_key_id,
        "aws_secret_access_key": settings.s3_secret_access_key,
    }
    if settings.s3_endpoint_url:
        kwargs["endpoint_url"] = settings.s3_endpoint_url

    s3 = boto3.client("s3", **kwargs)
    s3.upload_fileobj(io.BytesIO(model_bytes), settings.ml_models_bucket, model_key)
    s3.put_object(Bucket=settings.ml_models_bucket, Key=flag_key, Body=version.encode())

    with tempfile.NamedTemporaryFile(suffix=".onnx", delete=False) as f:
        f.write(model_bytes)
        f.flush()
        mlflow.log_artifact(f.name, artifact_path="model")

    return version
