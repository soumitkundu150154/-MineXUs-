"""Health check route handlers."""

from datetime import datetime, timezone

from fastapi import APIRouter, Depends, Request, status
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.core.config import Settings
from app.core.exceptions import AppException
from app.db.session import check_db_connection, get_db
from app.schemas.health import HealthResponse

router = APIRouter(tags=["health"])


@router.get(
    "/health",
    response_model=HealthResponse,
    summary="Check backend and database health",
)
def get_health(
    request: Request,
    db: Session = Depends(get_db),
) -> HealthResponse:
    """Verify API availability and active SQLite database connectivity."""
    settings: Settings = request.app.state.settings
    try:
        check_db_connection(db)
    except SQLAlchemyError as exc:
        raise AppException(
            message="Database connectivity check failed.",
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            code="database_unavailable",
        ) from exc

    return HealthResponse(
        status="ok",
        app=settings.app_name,
        version=settings.app_version,
        environment=settings.app_env,
        database="connected",
        timestamp=datetime.now(timezone.utc),
    )
