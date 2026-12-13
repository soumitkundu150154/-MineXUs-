"""Pydantic response schemas for health endpoints."""

from datetime import datetime
from typing import Literal

from pydantic import BaseModel


class HealthResponse(BaseModel):
    """Health check response returned by GET /api/health."""

    status: Literal["ok", "degraded"]
    app: str
    version: str
    environment: str
    database: str
    timestamp: datetime
