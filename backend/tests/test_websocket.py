"""Tests for M3 authenticated WebSocket engine, real-time messaging, deletion, and presence."""

from pathlib import Path
import time

from fastapi.testclient import TestClient
import pytest
from sqlalchemy import select
from starlette.websockets import WebSocketDisconnect

from app.core.config import Settings
from app.core.security import hash_credential
from app.main import create_app
from app.models import Message, Participant, Room

TOKEN_P1 = "ws-secret-token-participant-one"
TOKEN_P2 = "ws-secret-token-participant-two"
TOKEN_OTHER_ROOM = "ws-secret-token-other-room"


def _make_settings(
    db_path: Path,
    *,
    auth_timeout: float = 5.0,
) -> Settings:
    return Settings(
        app_env="test",
        sqlite_db_path=str(db_path),
        participant_1_name="Alice",
        participant_2_name="Bob",
        participant_1_token=TOKEN_P1,
        participant_2_token=TOKEN_P2,
        initial_room_name="Alice & Bob",
        ws_auth_timeout_seconds=auth_timeout,
    )


def _auth_headers(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def test_ws_authentication_success_and_ping_pong(tmp_path: Path) -> None:
    db_path = tmp_path / "ws_auth.db"
    with TestClient(create_app(_make_settings(db_path))) as client:
        with client.websocket_connect("/ws") as ws:
            ws.send_json({"type": "authenticate", "payload": {"token": TOKEN_P1}})
            auth_event = ws.receive_json()

            assert auth_event["type"] == "authenticated"
            payload = auth_event["payload"]
            assert payload["participant"]["display_name"] == "Alice"
            assert payload["room"]["name"] == "Alice & Bob"
            assert len(payload["participants"]) == 2
            assert payload["participant"]["id"] in payload["online_participant_ids"]

            ws.send_json({"type": "ping", "payload": {}})
            pong = ws.receive_json()
            assert pong["type"] == "pong"
            assert "timestamp" in pong["payload"]


def test_ws_rejects_invalid_credentials_non_auth_first_event_and_query_token(
    tmp_path: Path,
) -> None:
    db_path = tmp_path / "ws_bad_auth.db"
    with TestClient(create_app(_make_settings(db_path))) as client:
        # Invalid token
        with client.websocket_connect("/ws") as ws:
            ws.send_json({"type": "authenticate", "payload": {"token": "wrong-token"}})
            fail_event = ws.receive_json()
            assert fail_event["type"] == "authentication_failed"
            assert fail_event["payload"]["code"] == "invalid_credentials"
            with pytest.raises(WebSocketDisconnect):
                ws.receive_json()

        # Sending chat message before authenticate
        with client.websocket_connect("/ws") as ws:
            ws.send_json({"type": "send_message", "payload": {"content": "hi"}})
            fail_event = ws.receive_json()
            assert fail_event["type"] == "authentication_failed"
            assert fail_event["payload"]["code"] == "authentication_required"
            with pytest.raises(WebSocketDisconnect):
                ws.receive_json()

        # Token in query parameter must be rejected
        with client.websocket_connect(f"/ws?token={TOKEN_P1}") as ws:
            fail_event = ws.receive_json()
            assert fail_event["type"] == "authentication_failed"
            assert fail_event["payload"]["code"] == "query_token_forbidden"
            with pytest.raises(WebSocketDisconnect):
                ws.receive_json()


def test_ws_authentication_timeout(tmp_path: Path) -> None:
    db_path = tmp_path / "ws_timeout.db"
    with TestClient(create_app(_make_settings(db_path, auth_timeout=0.1))) as client:
        with client.websocket_connect("/ws") as ws:
            time.sleep(0.2)
            fail_event = ws.receive_json()
            assert fail_event["type"] == "authentication_failed"
            assert fail_event["payload"]["code"] == "authentication_timeout"
            with pytest.raises(WebSocketDisconnect):
                ws.receive_json()


def test_unauthenticated_client_receives_no_broadcasts_and_two_client_realtime_flow(
    tmp_path: Path,
) -> None:
    db_path = tmp_path / "ws_realtime.db"
    with TestClient(create_app(_make_settings(db_path))) as client:
        with (
            client.websocket_connect("/ws") as ws_unauth,
            client.websocket_connect("/ws") as ws_p1,
        ):
            ws_p1.send_json({"type": "authenticate", "payload": {"token": TOKEN_P1}})
            auth1 = ws_p1.receive_json()
            assert auth1["type"] == "authenticated"
            p1_id = auth1["payload"]["participant"]["id"]

            with client.websocket_connect("/ws") as ws_p2:
                ws_p2.send_json({"type": "authenticate", "payload": {"token": TOKEN_P2}})
                auth2 = ws_p2.receive_json()
                assert auth2["type"] == "authenticated"
                p2_id = auth2["payload"]["participant"]["id"]

                # P1 receives P2 online presence update
                presence_on = ws_p1.receive_json()
                assert presence_on["type"] == "presence_update"
                assert presence_on["payload"]["participant_id"] == p2_id
                assert presence_on["payload"]["is_online"] is True

                # P1 sends a real-time message
                ws_p1.send_json(
                    {
                        "type": "send_message",
                        "payload": {
                            "content": "Real-time hello ❤️",
                            "client_message_id": "local-1",
                        },
                    }
                )

                ack1 = ws_p1.receive_json()
                delivered2 = ws_p2.receive_json()

                assert ack1["type"] == "new_message"
                assert ack1["payload"]["client_message_id"] == "local-1"
                assert ack1["payload"]["message"]["sender_id"] == p1_id
                assert ack1["payload"]["message"]["content"] == "Real-time hello ❤️"

                assert delivered2["type"] == "new_message"
                assert delivered2["payload"]["message"]["id"] == ack1["payload"]["message"]["id"]
                assert delivered2["payload"]["message"]["sender_id"] == p1_id
                assert delivered2["payload"]["message"]["content"] == "Real-time hello ❤️"

                msg_id = ack1["payload"]["message"]["id"]

                # Unauthorized delete by P2 fails cleanly without deleting
                ws_p2.send_json(
                    {"type": "delete_message", "payload": {"message_id": msg_id}}
                )
                err_event = ws_p2.receive_json()
                assert err_event["type"] == "error"
                assert err_event["payload"]["code"] == "forbidden_message_delete"

                # P1 deletes own message -> both clients receive message_deleted
                ws_p1.send_json(
                    {"type": "delete_message", "payload": {"message_id": msg_id}}
                )
                del1 = ws_p1.receive_json()
                del2 = ws_p2.receive_json()

                assert del1["type"] == "message_deleted"
                assert del1["payload"]["message"]["id"] == msg_id
                assert del1["payload"]["message"]["is_deleted"] is True
                assert del1["payload"]["message"]["content"] is None
                assert del2 == del1

            # After P2 exits context, P1 receives offline presence update
            presence_off = ws_p1.receive_json()
            assert presence_off["type"] == "presence_update"
            assert presence_off["payload"]["participant_id"] == p2_id
            assert presence_off["payload"]["is_online"] is False

            # Unauthenticated socket still received nothing (timeout triggers cleanly)
            ws_unauth.send_json({"type": "authenticate", "payload": {"token": TOKEN_P2}})
            unauth_check = ws_unauth.receive_json()
            assert unauth_check["type"] == "authenticated"


def test_ws_validation_errors_and_persistence_after_disconnect(tmp_path: Path) -> None:
    db_path = tmp_path / "ws_persist.db"
    settings = _make_settings(db_path)

    with TestClient(create_app(settings)) as client:
        with client.websocket_connect("/ws") as ws_p1:
            ws_p1.send_json({"type": "authenticate", "payload": {"token": TOKEN_P1}})
            assert ws_p1.receive_json()["type"] == "authenticated"

            # Malformed JSON
            ws_p1.send_text("not-json")
            assert ws_p1.receive_json()["type"] == "error"

            # Unknown event type
            ws_p1.send_json({"type": "unknown_event", "payload": {}})
            err_unknown = ws_p1.receive_json()
            assert err_unknown["type"] == "error"
            assert err_unknown["payload"]["code"] == "unsupported_event_type"

            # Empty / whitespace / unknown message_type / spoofed field rejected
            ws_p1.send_json({"type": "send_message", "payload": {"content": "   "}})
            assert ws_p1.receive_json()["payload"]["code"] == "invalid_message_content"

            ws_p1.send_json(
                {
                    "type": "send_message",
                    "payload": {"content": "hi", "message_type": "video"},
                }
            )
            assert ws_p1.receive_json()["payload"]["code"] == "invalid_message_type"

            ws_p1.send_json(
                {
                    "type": "send_message",
                    "payload": {"content": "hi", "sender_id": "spoof"},
                }
            )
            assert ws_p1.receive_json()["payload"]["code"] == "invalid_payload"

            # Valid message persisted to SQLite
            ws_p1.send_json(
                {"type": "send_message", "payload": {"content": "Persisted over WS"}}
            )
            ack = ws_p1.receive_json()
            assert ack["type"] == "new_message"
            saved_id = ack["payload"]["message"]["id"]

        # Verify persisted via REST even after WebSocket disconnected
        rest_history = client.get("/api/messages", headers=_auth_headers(TOKEN_P2))
        assert rest_history.status_code == 200
        assert [m["id"] for m in rest_history.json()["items"]] == [saved_id]
        assert rest_history.json()["items"][0]["content"] == "Persisted over WS"


def test_ws_multiple_connections_per_participant_and_cleanup(tmp_path: Path) -> None:
    db_path = tmp_path / "ws_multi.db"
    with TestClient(create_app(_make_settings(db_path))) as client:
        with client.websocket_connect("/ws") as ws_p2:
            ws_p2.send_json({"type": "authenticate", "payload": {"token": TOKEN_P2}})
            assert ws_p2.receive_json()["type"] == "authenticated"

            ws_p1_tab1 = client.websocket_connect("/ws")
            s1 = ws_p1_tab1.__enter__()
            s1.send_json({"type": "authenticate", "payload": {"token": TOKEN_P1}})
            auth_p1 = s1.receive_json()
            p1_id = auth_p1["payload"]["participant"]["id"]

            # P2 sees P1 come online once
            on_event = ws_p2.receive_json()
            assert on_event["type"] == "presence_update"
            assert on_event["payload"]["is_online"] is True

            # P1 opens a second browser tab
            ws_p1_tab2 = client.websocket_connect("/ws")
            s2 = ws_p1_tab2.__enter__()
            s2.send_json({"type": "authenticate", "payload": {"token": TOKEN_P1}})
            assert s2.receive_json()["type"] == "authenticated"

            # Closing tab 1 must NOT mark P1 offline while tab 2 is still connected
            ws_p1_tab1.__exit__(None, None, None)

            # Verify via a message from tab 2 that P2 has NOT received an offline event
            s2.send_json({"type": "send_message", "payload": {"content": "From tab 2"}})
            ack2 = s2.receive_json()
            assert ack2["type"] == "new_message"
            msg_on_p2 = ws_p2.receive_json()
            assert msg_on_p2["type"] == "new_message"
            assert msg_on_p2["payload"]["message"]["content"] == "From tab 2"

            # Closing tab 2 finally marks P1 offline
            ws_p1_tab2.__exit__(None, None, None)
            off_event = ws_p2.receive_json()
            assert off_event["type"] == "presence_update"
            assert off_event["payload"]["participant_id"] == p1_id
            assert off_event["payload"]["is_online"] is False

        # All sockets closed -> manager room bucket cleaned up
        assert client.app.state.ws_manager._rooms == {}


def test_ws_cross_room_isolation(tmp_path: Path) -> None:
    db_path = tmp_path / "ws_cross_room.db"
    with TestClient(create_app(_make_settings(db_path))) as client:
        with client.app.state.session_factory() as db:
            room_b = Room(name="Second Private Room", is_active=True)
            db.add(room_b)
            db.flush()
            p_other = Participant(
                room_id=room_b.id,
                display_name="Outsider",
                token_hash=hash_credential(TOKEN_OTHER_ROOM),
                is_active=True,
            )
            db.add(p_other)
            db.commit()

        with (
            client.websocket_connect("/ws") as ws_room_a,
            client.websocket_connect("/ws") as ws_room_b,
        ):
            ws_room_a.send_json({"type": "authenticate", "payload": {"token": TOKEN_P1}})
            assert ws_room_a.receive_json()["type"] == "authenticated"

            ws_room_b.send_json(
                {"type": "authenticate", "payload": {"token": TOKEN_OTHER_ROOM}}
            )
            assert ws_room_b.receive_json()["type"] == "authenticated"

            # Send message in Room A
            ws_room_a.send_json(
                {"type": "send_message", "payload": {"content": "Room A only"}}
            )
            assert ws_room_a.receive_json()["type"] == "new_message"

            # Room B sends ping -> next frame on Room B must be pong, NOT Room A's message
            ws_room_b.send_json({"type": "ping", "payload": {}})
            next_b = ws_room_b.receive_json()
            assert next_b["type"] == "pong"

            with client.app.state.session_factory() as db:
                msgs_b = list(
                    db.execute(
                        select(Message).where(Message.room_id == room_b.id)
                    ).scalars()
                )
                assert msgs_b == []
