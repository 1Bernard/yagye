"""Customer churn prediction request / response schemas."""

from pydantic import BaseModel, Field


class CustomerChurnRequest(BaseModel):
    customer_id: str


class CustomerChurnResponse(BaseModel):
    customer_id: str
    churn_score: float = Field(ge=0.0, le=1.0)
    churn_risk: str  # "low" | "medium" | "high"
    model_version: str
    feature_source: str
