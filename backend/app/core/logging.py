"""Structured production-safe logging configuration and sanitizers."""

import logging
import sys

from sqlalchemy.engine import make_url

from app.core.config import Settings


def configure_logging(settings: Settings) -> None:
    """Configure structured UTC logging without exposing secrets or message payloads."""
    level = logging.DEBUG if settings.debug else logging.INFO
    formatter = logging.Formatter(
        fmt="%(asctime)sZ %(levelname)s [%(name)s] %(message)s",
        datefmt="%Y-%m-%dT%H:%M:%S",
    )
    formatter.converter = _utc_converter

    root_logger = logging.getLogger()
    root_logger.setLevel(level)

    if not root_logger.handlers:
        handler = logging.StreamHandler(sys.stdout)
        handler.setFormatter(formatter)
        root_logger.addHandler(handler)
    else:
        for handler in root_logger.handlers:
            handler.setFormatter(formatter)

    # Never log SQL bind parameters (which contain private message content)
    logging.getLogger("sqlalchemy.engine").setLevel(logging.WARNING)


def _utc_converter(seconds: float | None):
    import time

    return time.gmtime(seconds)


def sanitize_database_target(database_url: str) -> str:
    """Return a credential-free description of the database target for logs."""
    try:
        parsed = make_url(database_url)
        if parsed.drivername.startswith("sqlite"):
            return f"sqlite:///{parsed.database or ':memory:'}"
        host = parsed.host or "unknown"
        db_name = parsed.database or ""
        return f"{parsed.drivername}://{host}/{db_name}"
    except Exception:
        return "database"
