"""Production hardening tests: config validation, token rotation, WS origin, bounds & logging."""

import logging
from pathlib import Path

from fastapi.testclient import TestClient
import pytest
from starlette.websockets import WebSocketDisconnect

from app.core.config import Settings
from app.main import create_app


def test_production_config_validation_rejects_wildcard_cors_and_debug(
    tmp_path: Path,
) -> None:
    db_path = tmp_path / "prod_cfg.db"

    with pytest.raises(ValueError, match="Wildcard"):
        create_app(
            Settings(
                app_env="production",
                debug=False,
                sqlite_db_path=str(db_path),
                cors_origins="*",
                cors_origin_regex="",
            )
        )

    with pytest.raises(ValueError, match="DEBUG"):
        create_app(
            Settings(
                app_env="production",
                debug=True,
                sqlite_db_path=str(db_path),
                cors_origins="https://minexus.example.com",
                cors_origin_regex="",
            )
        )

    with pytest.raises(ValueError, match="WS_MAX_PAYLOAD_BYTES"):
        create_app(
            Settings(
                sqlite_db_path=str(db_path),
                ws_max_payload_bytes=512,
            )
        )

    # Valid production configuration succeeds
    app = create_app(
        Settings(
            app_env="production",
            debug=False,
            sqlite_db_path=str(db_path),
            cors_origins="https://minexus.example.com",
            cors_origin_regex="",
            ws_require_origin=True,
            participant_1_token="prod-token-one",
            participant_2_token="prod-token-two",
        )
    )
    with TestClient(app) as client:
        assert client.get("/api/health").status_code == 200


def test_token_rotation_and_swap_preserve_participants_and_messages(
    tmp_path: Path,
) -> None:
    db_path = tmp_path / "rotation.db"

    # Initial startup
    settings_v1 = Settings(
        sqlite_db_path=str(db_path),
        participant_1_token="initial-token-1",
        participant_2_token="initial-token-2",
    )
    with TestClient(create_app(settings_v1)) as client:
        p_resp = client.get(
            "/api/participants",
            headers={"Authorization": "Bearer initial-token-1"},
        )
        assert p_resp.status_code == 200
        p1_id = p_resp.json()["current_participant_id"]

        msg_resp = client.post(
            "/api/messages",
            json={"content": "Message before rotation"},
            headers={"Authorization": "Bearer initial-token-1"},
        )
        assert msg_resp.status_code == 201
        msg_id = msg_resp.json()["id"]

    # Restart with swapped tokens (tests two-pass UNIQUE token_hash rotation)
    settings_swapped = Settings(
        sqlite_db_path=str(db_path),
        participant_1_token="initial-token-2",
        participant_2_token="initial-token-1",
    )
    with TestClient(create_app(settings_swapped)) as client:
        swapped_p1 = client.get(
            "/api/participants",
            headers={"Authorization": "Bearer initial-token-2"},
        )
        assert swapped_p1.status_code == 200
        assert swapped_p1.json()["current_participant_id"] == p1_id

    # Restart with brand-new rotated tokens
    settings_v2 = Settings(
        sqlite_db_path=str(db_path),
        participant_1_token="rotated-token-1",
        participant_2_token="rotated-token-2",
    )
    with TestClient(create_app(settings_v2)) as client:
        # Old tokens are rejected
        assert (
            client.get(
                "/api/messages",
                headers={"Authorization": "Bearer initial-token-1"},
            ).status_code
            == 401
        )
        # Rotated tokens work and preserve participant ID & message history
        p_after = client.get(
            "/api/participants",
            headers={"Authorization": "Bearer rotated-token-1"},
        )
        assert p_after.status_code == 200
        assert p_after.json()["current_participant_id"] == p1_id

        history = client.get(
            "/api/messages",
            headers={"Authorization": "Bearer rotated-token-2"},
        )
        assert history.status_code == 200
        assert [m["id"] for m in history.json()["items"]] == [msg_id]


def test_ws_origin_validation_rejects_untrusted_and_missing_origin_when_required(
    tmp_path: Path,
) -> None:
    db_path = tmp_path / "ws_origin.db"
    settings = Settings(
        app_env="production",
        debug=False,
        sqlite_db_path=str(db_path),
        cors_origins="https://minexus.example.com",
        cors_origin_regex="",
        ws_require_origin=True,
        participant_1_token="origin-token-1",
        participant_2_token="origin-token-2",
    )
    with TestClient(create_app(settings)) as client:
        # Untrusted origin rejected
        with client.websocket_connect(
            "/ws",
            headers={"Origin": "https://evil.example.com"},
        ) as ws:
            event = ws.receive_json()
            assert event["type"] == "authentication_failed"
            assert event["payload"]["code"] == "invalid_origin"
            with pytest.raises(WebSocketDisconnect):
                ws.receive_json()

        # Missing origin rejected when ws_require_origin=True
        with client.websocket_connect("/ws") as ws:
            event = ws.receive_json()
            assert event["type"] == "authentication_failed"
            assert event["payload"]["code"] == "invalid_origin"
            with pytest.raises(WebSocketDisconnect):
                ws.receive_json()

        # Trusted origin allowed
        with client.websocket_connect(
            "/ws",
            headers={"Origin": "https://minexus.example.com"},
        ) as ws:
            ws.send_json(
                {"type": "authenticate", "payload": {"token": "origin-token-1"}}
            )
            event = ws.receive_json()
            assert event["type"] == "authenticated"


def test_ws_payload_bounds_error_burst_and_connection_limit(tmp_path: Path) -> None:
    db_path = tmp_path / "ws_bounds.db"
    settings = Settings(
        sqlite_db_path=str(db_path),
        participant_1_token="bounds-token-1",
        participant_2_token="bounds-token-2",
        ws_max_payload_bytes=1024,
        ws_max_connections_per_participant=2,
        ws_max_invalid_events=3,
    )
    with TestClient(create_app(settings)) as client:
        # Oversized auth frame rejected cleanly
        with client.websocket_connect("/ws") as ws:
            ws.send_text("x" * 1500)
            fail = ws.receive_json()
            assert fail["type"] == "authentication_failed"
            assert fail["payload"]["code"] == "payload_too_large"
            with pytest.raises(WebSocketDisconnect):
                ws.receive_json()

        # Oversized post-auth frame + repeated invalid events close socket
        with client.websocket_connect("/ws") as ws:
            ws.send_json(
                {"type": "authenticate", "payload": {"token": "bounds-token-1"}}
            )
            assert ws.receive_json()["type"] == "authenticated"

            ws.send_text("y" * 1500)
            err1 = ws.receive_json()
            assert err1["payload"]["code"] == "payload_too_large"

            ws.send_text("not-json")
            err2 = ws.receive_json()
            assert err2["payload"]["code"] == "malformed_event"

            ws.send_json({"type": "bad_type", "payload": {}})
            err3 = ws.receive_json()
            assert err3["payload"]["code"] == "unsupported_event_type"

            burst_close = ws.receive_json()
            assert burst_close["payload"]["code"] == "too_many_invalid_events"
            with pytest.raises(WebSocketDisconnect):
                ws.receive_json()

        # Per-participant concurrent connection limit enforced
        ws1_cm = client.websocket_connect("/ws")
        ws2_cm = client.websocket_connect("/ws")
        ws3_cm = client.websocket_connect("/ws")
        with ws1_cm as ws1, ws2_cm as ws2, ws3_cm as ws3:
            ws1.send_json(
                {"type": "authenticate", "payload": {"token": "bounds-token-1"}}
            )
            assert ws1.receive_json()["type"] == "authenticated"

            ws2.send_json(
                {"type": "authenticate", "payload": {"token": "bounds-token-1"}}
            )
            assert ws2.receive_json()["type"] == "authenticated"

            ws3.send_json(
                {"type": "authenticate", "payload": {"token": "bounds-token-1"}}
            )
            limit_err = ws3.receive_json()
            assert limit_err["type"] == "authentication_failed"
            assert limit_err["payload"]["code"] == "connection_limit_exceeded"
            with pytest.raises(WebSocketDisconnect):
                ws3.receive_json()


def test_logs_never_contain_tokens_or_private_message_content(
    tmp_path: Path,
    caplog: pytest.LogCaptureFixture,
) -> None:
    db_path = tmp_path / "logging_hygiene.db"
    secret_1 = "super-secret-token-alpha-999"
    secret_2 = "super-secret-token-beta-999"
    private_text = "ultra-private-message-content-xyz"

    settings = Settings(
        sqlite_db_path=str(db_path),
        participant_1_token=secret_1,
        participant_2_token=secret_2,
    )

    with caplog.at_level(logging.INFO):
        with TestClient(create_app(settings)) as client:
            client.post(
                "/api/messages",
                json={"content": private_text},
                headers={"Authorization": f"Bearer {secret_1}"},
            )
            client.get(
                "/api/messages",
                headers={"Authorization": "Bearer wrong-secret-probe"},
            )
            with client.websocket_connect("/ws") as ws:
                ws.send_json(
                    {"type": "authenticate", "payload": {"token": secret_2}}
                )
                assert ws.receive_json()["type"] == "authenticated"
                ws.send_json(
                    {
                        "type": "send_message",
                        "payload": {"content": private_text},
                    }
                )
                assert ws.receive_json()["type"] == "new_message"

    combined_logs = "\n".join(record.getMessage() for record in caplog.records)
    assert secret_1 not in combined_logs
    assert secret_2 not in combined_logs
    assert "wrong-secret-probe" not in combined_logs
    assert private_text not in combined_logs
