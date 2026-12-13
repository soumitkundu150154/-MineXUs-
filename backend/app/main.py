"""FastAPI application factory and entrypoint for MineXus."""

from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
import logging

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.routes import health, messages, participants, ws
from app.core.config import Settings, get_settings
from app.core.exceptions import register_exception_handlers
from app.core.logging import configure_logging, sanitize_database_target
from app.db.session import create_db_engine, create_session_factory, init_db
from app.services.ws_manager import ConnectionManager

logger = logging.getLogger(__name__)


def create_app(settings: Settings | None = None) -> FastAPI:
    """Build and configure the FastAPI application instance."""
    resolved_settings = settings or get_settings()
    configure_logging(resolved_settings)
    resolved_settings.validate_runtime_settings()

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        db_url = resolved_settings.resolved_database_url
        logger.info(
            "Starting %s env=%s db=%s",
            resolved_settings.app_name,
            resolved_settings.app_env,
            sanitize_database_target(db_url),
        )
        engine = create_db_engine(db_url)
        session_factory = create_session_factory(engine)
        init_db(engine, session_factory=session_factory, settings=resolved_settings)

        app.state.settings = resolved_settings
        app.state.engine = engine
        app.state.session_factory = session_factory
        app.state.ws_manager = ConnectionManager(
            max_connections_per_participant=resolved_settings.ws_max_connections_per_participant
        )

        try:
            yield
        finally:
            logger.info("Shutting down %s", resolved_settings.app_name)
            engine.dispose()

    application = FastAPI(
        title=resolved_settings.app_name,
        version=resolved_settings.app_version,
        debug=resolved_settings.debug,
        lifespan=lifespan,
    )

    # Pre-populate state for tools/tests that inspect before lifespan enters
    application.state.settings = resolved_settings
    application.state.ws_manager = ConnectionManager(
        max_connections_per_participant=resolved_settings.ws_max_connections_per_participant
    )

    cors_origins = resolved_settings.cors_origins_list
    cors_regex = resolved_settings.resolved_cors_origin_regex
    allow_credentials = "*" not in cors_origins

    application.add_middleware(
        CORSMiddleware,
        allow_origins=cors_origins,
        allow_origin_regex=cors_regex,
        allow_credentials=allow_credentials,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    register_exception_handlers(application)
    application.include_router(health.router, prefix="/api")
    application.include_router(messages.router, prefix="/api")
    application.include_router(participants.router, prefix="/api")
    application.include_router(ws.router)

    @application.get("/", tags=["meta"])
    def get_root() -> dict[str, str]:
        """Minimal service metadata endpoint."""
        return {
            "app": resolved_settings.app_name,
            "version": resolved_settings.app_version,
            "health": "/api/health",
        }

    return application


app = create_app()


if __name__ == "__main__":
    import uvicorn

    settings = get_settings()
    uvicorn.run(
        "app.main:app",
        host=settings.host,
        port=settings.port,
        reload=settings.debug,
    )
