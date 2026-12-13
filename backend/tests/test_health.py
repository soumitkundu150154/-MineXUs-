"""Tests for FastAPI foundation, SQLite initialization, CORS, and error handling."""

from pathlib import Path

from fastapi import APIRouter
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.core.exceptions import AppException
from app.main import create_app


def test_health_endpoint_initializes_sqlite_and_returns_ok(tmp_path: Path) -> None:
    db_path = tmp_path / "persistent" / "minexus.db"
    settings = Settings(
        app_env="test",
        sqlite_db_path=str(db_path),
        cors_origins="https://preview.example.com",
        cors_origin_regex="",
    )
    app = create_app(settings)

    with TestClient(app) as client:
        response = client.get("/api/health")

    assert response.status_code == 200
    payload = response.json()
    assert payload["status"] == "ok"
    assert payload["app"] == "MineXus API"
    assert payload["environment"] == "test"
    assert payload["database"] == "connected"
    assert "timestamp" in payload
    assert db_path.exists()


def test_cors_allows_configured_origin_and_localhost_regex(tmp_path: Path) -> None:
    db_path = tmp_path / "cors.db"
    settings = Settings(
        sqlite_db_path=str(db_path),
        cors_origins="https://app.example.com",
        cors_origin_regex=r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
    )
    app = create_app(settings)

    with TestClient(app) as client:
        allowed = client.get("/api/health", headers={"Origin": "https://app.example.com"})
        localhost_dev = client.get("/api/health", headers={"Origin": "http://localhost:54321"})
        disallowed = client.get("/api/health", headers={"Origin": "https://evil.example.com"})

    assert allowed.headers.get("access-control-allow-origin") == "https://app.example.com"
    assert localhost_dev.headers.get("access-control-allow-origin") == "http://localhost:54321"
    assert disallowed.headers.get("access-control-allow-origin") is None


def test_structured_exception_handlers(tmp_path: Path) -> None:
    db_path = tmp_path / "errors.db"
    settings = Settings(sqlite_db_path=str(db_path))
    app = create_app(settings)

    extra_router = APIRouter()

    @extra_router.get("/boom")
    def trigger_app_error() -> None:
        raise AppException("Controlled failure", status_code=400, code="bad_request_test")

    app.include_router(extra_router, prefix="/api")

    with TestClient(app) as client:
        not_found = client.get("/api/does-not-exist")
        app_err = client.get("/api/boom")

    assert not_found.status_code == 404
    assert not_found.json()["error"]["code"] == "http_404"

    assert app_err.status_code == 400
    assert app_err.json() == {
        "error": {
            "code": "bad_request_test",
            "message": "Controlled failure",
        }
    }


def test_health_returns_503_when_database_check_fails(
    tmp_path: Path,
    monkeypatch,
) -> None:
    from sqlalchemy.exc import OperationalError

    db_path = tmp_path / "broken.db"
    settings = Settings(sqlite_db_path=str(db_path))
    app = create_app(settings)

    def _fail_db(_db) -> bool:
        raise OperationalError("SELECT 1", {}, Exception("disk offline"))

    monkeypatch.setattr("app.api.routes.health.check_db_connection", _fail_db)

    with TestClient(app) as client:
        response = client.get("/api/health")

    assert response.status_code == 503
    assert response.json()["error"]["code"] == "database_unavailable"
