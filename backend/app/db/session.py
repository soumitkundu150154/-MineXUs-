"""SQLAlchemy engine, SQLite initialization, and session dependency."""

from collections.abc import Generator
from pathlib import Path
from typing import Any

from fastapi import Request
from sqlalchemy import Engine, create_engine, event, text
from sqlalchemy.engine import make_url
from sqlalchemy.orm import Session, sessionmaker

from app.core.config import Settings
from app.db.base import Base
from app.db.init_db import ensure_initial_room_and_participants
import app.models  # noqa: F401 - Ensure ORM models are registered on Base.metadata


def _is_sqlite_url(database_url: str) -> bool:
    return make_url(database_url).drivername.startswith("sqlite")


def _ensure_sqlite_directory(database_url: str) -> None:
    """Create parent directory for file-backed SQLite databases if missing."""
    url = make_url(database_url)
    db_name = url.database
    if not db_name or db_name == ":memory:" or "mode=memory" in database_url:
        return

    db_path = Path(db_name)
    db_path.parent.mkdir(parents=True, exist_ok=True)


def create_db_engine(database_url: str) -> Engine:
    """Create a configured SQLAlchemy engine for the target database URL."""
    is_sqlite = _is_sqlite_url(database_url)
    connect_args: dict[str, Any] = {}

    if is_sqlite:
        _ensure_sqlite_directory(database_url)
        connect_args["check_same_thread"] = False

    engine = create_engine(
        database_url,
        connect_args=connect_args,
        pool_pre_ping=True,
    )

    if is_sqlite:
        is_memory = ":memory:" in database_url or "mode=memory" in database_url

        @event.listens_for(engine, "connect")
        def _configure_sqlite_connection(dbapi_connection: Any, _: Any) -> None:
            cursor = dbapi_connection.cursor()
            cursor.execute("PRAGMA foreign_keys=ON")
            if not is_memory:
                # WAL improves concurrent read/write responsiveness for SQLite
                cursor.execute("PRAGMA journal_mode=WAL")
            cursor.close()

    return engine


def create_session_factory(engine: Engine) -> sessionmaker[Session]:
    """Create a SQLAlchemy sessionmaker bound to the given engine."""
    return sessionmaker(
        bind=engine,
        autocommit=False,
        autoflush=False,
        expire_on_commit=False,
        class_=Session,
    )


def init_db(
    engine: Engine,
    session_factory: sessionmaker[Session] | None = None,
    settings: Settings | None = None,
) -> None:
    """Initialize SQLite schema, verify connectivity, and seed initial room data."""
    Base.metadata.create_all(bind=engine)
    with engine.connect() as connection:
        connection.execute(text("SELECT 1"))

    if session_factory is not None and settings is not None:
        with session_factory() as session:
            ensure_initial_room_and_participants(session, settings)


def check_db_connection(db: Session) -> bool:
    """Verify the active database session can execute a simple query."""
    db.execute(text("SELECT 1"))
    return True


def get_db(request: Request) -> Generator[Session, None, None]:
    """Yield a managed SQLAlchemy session per request."""
    session_factory: sessionmaker[Session] = request.app.state.session_factory
    db = session_factory()
    try:
        yield db
    finally:
        db.close()
