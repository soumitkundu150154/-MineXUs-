"""Environment-based application configuration with production validation."""

from functools import lru_cache
import hmac
import json
from pathlib import Path
import re

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Application settings loaded from environment variables or `.env`."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=False,
        extra="ignore",
    )

    app_name: str = "MineXus API"
    app_env: str = "development"
    app_version: str = "0.1.0"
    debug: bool = False

    # Database configuration supporting local dev and Render persistent disk
    database_url: str | None = None
    sqlite_db_path: str = "./data/minexus.db"

    # Configurable CORS & WebSocket trusted origins
    cors_origins: str = "http://localhost:3000,http://localhost:8080,http://127.0.0.1:8080"
    cors_origin_regex: str | None = (
        r"^https?://(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$"
    )
    ws_require_origin: bool = False

    host: str = "0.0.0.0"
    port: int = 8001

    # WebSocket security and abuse limits
    ws_auth_timeout_seconds: float = 10.0
    ws_max_payload_bytes: int = 16384
    ws_max_connections_per_participant: int = 10
    ws_max_invalid_events: int = 10

    # Initial room and two-participant credential configuration
    initial_room_name: str = "MineXus Private Room"
    participant_1_name: str = "Participant 1"
    participant_2_name: str = "Participant 2"
    participant_1_token: str | None = None
    participant_2_token: str | None = None

    @property
    def is_production(self) -> bool:
        """Return True when running in production environment."""
        return self.app_env.strip().lower() == "production"

    @property
    def resolved_database_url(self) -> str:
        """Return the effective SQLAlchemy database URL."""
        if self.database_url and self.database_url.strip():
            return self.database_url.strip()

        raw_path = self.sqlite_db_path.strip()
        if raw_path == ":memory:":
            return "sqlite:///:memory:"

        resolved_path = Path(raw_path).expanduser().resolve()
        return f"sqlite:///{resolved_path.as_posix()}"

    @property
    def cors_origins_list(self) -> list[str]:
        """Parse configured CORS origins into a clean list."""
        raw = self.cors_origins.strip()
        if not raw:
            return []

        if raw.startswith("["):
            parsed = json.loads(raw)
            if isinstance(parsed, list):
                return [
                    str(item).strip().rstrip("/")
                    for item in parsed
                    if str(item).strip()
                ]

        return [
            origin.strip().rstrip("/")
            for origin in raw.split(",")
            if origin.strip()
        ]

    @property
    def resolved_cors_origin_regex(self) -> str | None:
        """Return the configured CORS origin regex or None if blank."""
        if self.cors_origin_regex is None:
            return None
        cleaned = self.cors_origin_regex.strip()
        return cleaned or None

    def is_ws_origin_allowed(self, origin: str | None) -> bool:
        """Validate WebSocket upgrade Origin against configured trusted origins."""
        if origin is None or not origin.strip():
            return not self.ws_require_origin

        normalized = origin.strip().rstrip("/")
        allowed_origins = self.cors_origins_list
        if not self.is_production and "*" in allowed_origins:
            return True

        if normalized in allowed_origins:
            return True

        regex = self.resolved_cors_origin_regex
        if regex is not None:
            return re.fullmatch(regex, normalized) is not None

        return False

    def validate_participant_tokens(self) -> tuple[str | None, str | None]:
        """Normalize and validate that configured participant tokens are distinct."""
        token_1 = (
            self.participant_1_token.strip()
            if self.participant_1_token and self.participant_1_token.strip()
            else None
        )
        token_2 = (
            self.participant_2_token.strip()
            if self.participant_2_token and self.participant_2_token.strip()
            else None
        )
        if token_1 is not None and token_2 is not None:
            if hmac.compare_digest(token_1, token_2):
                raise ValueError(
                    "PARTICIPANT_1_TOKEN and PARTICIPANT_2_TOKEN must be distinct."
                )
        return token_1, token_2

    def validate_runtime_settings(self) -> None:
        """Validate security and operational constraints for the configured environment."""
        self.validate_participant_tokens()

        if self.ws_auth_timeout_seconds <= 0:
            raise ValueError("WS_AUTH_TIMEOUT_SECONDS must be greater than 0.")
        if self.ws_max_payload_bytes < 1024:
            raise ValueError("WS_MAX_PAYLOAD_BYTES must be at least 1024 bytes.")
        if self.ws_max_connections_per_participant < 1:
            raise ValueError("WS_MAX_CONNECTIONS_PER_PARTICIPANT must be >= 1.")
        if self.ws_max_invalid_events < 1:
            raise ValueError("WS_MAX_INVALID_EVENTS must be >= 1.")

        if self.is_production:
            if self.debug:
                raise ValueError("DEBUG must be false when APP_ENV=production.")
            if "*" in self.cors_origins_list:
                raise ValueError(
                    "Wildcard '*' CORS_ORIGINS is not permitted in production."
                )


@lru_cache
def get_settings() -> Settings:
    """Return a cached Settings instance."""
    return Settings()
