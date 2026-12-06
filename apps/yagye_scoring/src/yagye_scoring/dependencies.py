"""FastAPI dependency injection helpers."""

import secrets
from typing import Annotated

from fastapi import Depends, HTTPException, Request, Security
from fastapi.security import APIKeyHeader

from yagye_scoring.config import settings
from yagye_scoring.registry import ModelRegistry

_api_key_header = APIKeyHeader(name="x-api-key", auto_error=False)


def get_registry(request: Request) -> ModelRegistry:
    return request.app.state.registry  # type: ignore[no-any-return]


async def verify_api_key(key: Annotated[str | None, Security(_api_key_header)] = None) -> None:
    """Verify x-api-key header against SCORING_API_KEY env var.

    Auth is disabled when SCORING_API_KEY is not set (development convenience).
    In production the key must be present and match exactly.
    """
    configured = settings.api_key
    if not configured:
        return
    if not key or not secrets.compare_digest(key, configured):
        raise HTTPException(status_code=401, detail="Invalid or missing API key")


Registry = Annotated[ModelRegistry, Depends(get_registry)]
ScoringAuth = Depends(verify_api_key)
