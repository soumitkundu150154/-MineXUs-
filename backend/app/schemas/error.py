"""Shared OpenAPI error schemas and response metadata."""

from typing import Any

from pydantic import BaseModel, Field


class ErrorDetail(BaseModel):
    """Structured error body returned on failed API requests."""

    code: str = Field(..., examples=["invalid_credentials"])
    message: str = Field(..., examples=["Invalid participant credentials."])
    detail: Any = None


class ErrorResponse(BaseModel):
    """Standard error envelope returned by exception handlers."""

    error: ErrorDetail


COMMON_AUTH_RESPONSES: dict[int | str, dict[str, Any]] = {
    401: {
        "model": ErrorResponse,
        "description": "Missing or invalid participant Bearer credentials.",
    },
    403: {
        "model": ErrorResponse,
        "description": "Participant or room is inactive, or action is forbidden.",
    },
    503: {
        "model": ErrorResponse,
        "description": "Database service unavailable.",
    },
}
