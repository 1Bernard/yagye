"""Base class for all ONNX-backed ML models.

Each subclass implements:
  - rule_based_predict(): replicates current static logic, used when ONNX not loaded
  - _build_feature_vector(): converts a features dict to a numpy array

At P20, all models start with is_loaded=False. After P22 training, ONNX files
are uploaded to S3 and the registry loads them on next startup.
"""

from __future__ import annotations

import os
from abc import ABC, abstractmethod
from typing import Any

import numpy as np

try:
    import onnxruntime as ort

    _ORT_AVAILABLE = True
except ImportError:
    _ORT_AVAILABLE = False

from yagye_scoring.shared.logging import get_logger

logger = get_logger(__name__)


class BaseMLModel(ABC):
    def __init__(self, model_name: str) -> None:
        self.model_name = model_name
        self.version: str = "rule_based_fallback"
        self.is_loaded: bool = False
        self._session: Any = None  # ort.InferenceSession when loaded
        self._input_name: str = ""

    def load_from_path(self, path: str, version: str | None = None) -> None:
        if not _ORT_AVAILABLE:
            logger.warning("onnxruntime not installed — staying on rule-based fallback")
            return
        if not os.path.exists(path):
            logger.warning("model_file_not_found", path=path, model=self.model_name)
            return
        try:
            self._session = ort.InferenceSession(path, providers=["CPUExecutionProvider"])
            self._input_name = self._session.get_inputs()[0].name
            # Training/serving skew guard: refuse a model whose input width does not
            # match the serving feature vector. Inference would fail on every call;
            # staying on the rule-based fallback is safer and visible in logs.
            expected = self._expected_feature_count()
            shape = self._session.get_inputs()[0].shape
            width = shape[-1] if shape else None
            if expected is not None and isinstance(width, int) and width != expected:
                logger.error(
                    "model_feature_width_mismatch",
                    model=self.model_name,
                    onnx_width=width,
                    serving_width=expected,
                )
                self._session = None
                return
            self.is_loaded = True
            if version:
                self.version = version
            else:
                # Fallback: parse version from path: .../routing_native_rail/v1.0.0/model.onnx
                parts = path.split(os.sep)
                if "v" in "".join(parts[-3:]):
                    self.version = next((p for p in reversed(parts) if p.startswith("v")), "v0.0.0")
            logger.info("model_loaded", model=self.model_name, version=self.version)
        except Exception as exc:
            logger.error("model_load_failed", model=self.model_name, error=str(exc))

    def _run_onnx(self, feature_vector: np.ndarray) -> float:
        output = self._session.run(None, {self._input_name: feature_vector})
        # Classifier ONNX output (sklearn/XGBoost): [labels, probabilities]
        #   probabilities shape: (batch, 2) — index 1 is P(class=1).
        #   skl2onnx may emit probabilities as a list of {class: prob} dicts (ZipMap).
        # Regressor ONNX output: [predictions] with shape (batch, 1) or (batch,).
        if len(output) >= 2:
            probs = output[1]
            first = probs[0]
            if isinstance(first, dict):
                return float(first.get(1, first.get("1", 0.0)))
            return float(np.asarray(first).reshape(-1)[-1])
        return float(np.asarray(output[0]).reshape(-1)[0])

    def _expected_feature_count(self) -> int | None:
        """Width of the serving feature vector, or None if unknown."""
        try:
            return int(self._build_feature_vector({}).shape[-1])
        except Exception:
            return None

    @abstractmethod
    def _build_feature_vector(self, features: dict[str, Any]) -> np.ndarray:
        """Convert a features dict to a (1, n_features) float32 array."""

    @abstractmethod
    def rule_based_predict(self, features: dict[str, Any]) -> float:
        """Fallback prediction when ONNX model is not loaded."""

    def predict(self, features: dict[str, Any]) -> float:
        clean_features = {k: v for k, v in features.items() if v is not None}
        if self.is_loaded:
            try:
                x = self._build_feature_vector(clean_features)
                val = float(self._run_onnx(x))
                if not np.isnan(val) and not np.isinf(val):
                    return float(np.clip(val, 0.0, 1.0))
            except Exception as exc:
                logger.warning(
                    "onnx_inference_failed_falling_back",
                    model=self.model_name,
                    error=str(exc),
                )
        try:
            val = float(self.rule_based_predict(clean_features))
            if np.isnan(val) or np.isinf(val):
                return 0.5
            return float(np.clip(val, 0.0, 1.0))
        except Exception as exc:
            logger.warning(
                "rule_based_predict_failed",
                model=self.model_name,
                error=str(exc),
            )
            return 0.5
