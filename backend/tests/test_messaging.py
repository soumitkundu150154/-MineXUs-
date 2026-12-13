"""Comprehensive tests for M2 database initialization, auth, and messaging REST APIs."""

from pathlib import Path

from fastapi.testclient import TestClient
import pytest
from sqlalchemy import inspect, select

from app.core.config import Settings
from app.core.exceptions import AppException
from app.core.security import hash_credential
from app.main import create_app
from app.models import MAX_MESSAGE_LENGTH, Message, Participant, Room
from app.services.messaging_service import MessagingService

TOKEN_P1 = "test-secret-token-participant-one"
TOKEN_P2 = "test-secret-token-participant-two"
TOKEN_OTHER_ROOM = "test-secret-token-other-room"


def _make_settings(db_path: Path) -> Settings:
    return Settings(
        app_env="test",
        sqlite_db_path=str(db_path),
        participant_1_name="Alice",
        participant_2_name="Bob",
        participant_1_token=TOKEN_P1,
        participant_2_token=TOKEN_P2,
        initial_room_name="Alice & Bob",
    )


def _auth(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def test_db_initialization_seeds_one_room_and_two_participants_idempotently(
    tmp_path: Path,
) -> None:
    db_path = tmp_path / "m2_init.db"
    settings = _make_settings(db_path)

    # First startup
    with TestClient(create_app(settings)) as client:
        inspector = inspect(client.app.state.engine)
        assert {"rooms", "participants", "messages"}.issubset(
            set(inspector.get_table_names())
        )

    # Second startup against the exact same SQLite file must not duplicate rows
    with TestClient(create_app(settings)) as client:
        with client.app.state.session_factory() as db:
            rooms = list(db.execute(select(Room)).scalars())
            participants = list(db.execute(select(Participant)).scalars())

            assert len(rooms) == 1
            assert rooms[0].name == "Alice & Bob"
            assert len(participants) == 2
            assert {p.display_name for p in participants} == {"Alice", "Bob"}
            # Credentials must never be stored in plaintext
            for p in participants:
                assert p.token_hash is not None
                assert p.token_hash not in (TOKEN_P1, TOKEN_P2)
                assert len(p.token_hash) == 64


def test_duplicate_participant_tokens_rejected_on_startup(tmp_path: Path) -> None:
    db_path = tmp_path / "dup_tokens.db"
    settings = Settings(
        sqlite_db_path=str(db_path),
        participant_1_token="same-token",
        participant_2_token="same-token",
    )
    with pytest.raises(ValueError, match="distinct"):
        app = create_app(settings)
        with TestClient(app):
            pass


def test_create_retrieve_and_chronological_ordering(tmp_path: Path) -> None:
    db_path = tmp_path / "messages.db"
    with TestClient(create_app(_make_settings(db_path))) as client:
        r1 = client.post(
            "/api/messages",
            json={"content": "Hello! ❤️"},
            headers=_auth(TOKEN_P1),
        )
        r2 = client.post(
            "/api/messages",
            json={"content": "Hi there!"},
            headers=_auth(TOKEN_P2),
        )
        r3 = client.post(
            "/api/messages",
            json={"content": "How are you?"},
            headers=_auth(TOKEN_P1),
        )

        assert r1.status_code == 201
        assert r2.status_code == 201
        assert r3.status_code == 201

        m1 = r1.json()
        m2 = r2.json()
        m3 = r3.json()
        assert m1["room_id"] == m2["room_id"] == m3["room_id"]
        assert m1["sender_id"] == m3["sender_id"]
        assert m1["sender_id"] != m2["sender_id"]
        assert m1["message_type"] == "text"
        assert m1["is_deleted"] is False
        assert "created_at" in m1

        listing = client.get("/api/messages", headers=_auth(TOKEN_P2))
        assert listing.status_code == 200
        body = listing.json()
        assert body["limit"] == 50
        assert body["has_more"] is False
        assert [item["content"] for item in body["items"]] == [
            "Hello! ❤️",
            "Hi there!",
            "How are you?",
        ]

        single = client.get(f"/api/messages/{m1['id']}", headers=_auth(TOKEN_P2))
        assert single.status_code == 200
        assert single.json()["content"] == "Hello! ❤️"


def test_pagination_default_max_and_before_cursor(tmp_path: Path) -> None:
    db_path = tmp_path / "pagination.db"
    with TestClient(create_app(_make_settings(db_path))) as client:
        created_ids: list[str] = []
        for idx in range(1, 61):
            resp = client.post(
                "/api/messages",
                json={"content": f"msg-{idx}"},
                headers=_auth(TOKEN_P1 if idx % 2 else TOKEN_P2),
            )
            assert resp.status_code == 201
            created_ids.append(resp.json()["id"])

        # Default limit is 50 -> latest 50 (msg-11..msg-60) chronologically
        page1 = client.get("/api/messages", headers=_auth(TOKEN_P1))
        assert page1.status_code == 200
        data1 = page1.json()
        assert data1["limit"] == 50
        assert data1["has_more"] is True
        assert len(data1["items"]) == 50
        assert data1["items"][0]["content"] == "msg-11"
        assert data1["items"][-1]["content"] == "msg-60"
        assert data1["next_cursor"] == created_ids[10]

        # Fetch older messages using `before`
        page2 = client.get(
            f"/api/messages?before={data1['next_cursor']}&limit=50",
            headers=_auth(TOKEN_P1),
        )
        assert page2.status_code == 200
        data2 = page2.json()
        assert data2["has_more"] is False
        assert data2["next_cursor"] is None
        assert [m["content"] for m in data2["items"]] == [
            f"msg-{i}" for i in range(1, 11)
        ]

        # Enforce max limit 100
        max_ok = client.get("/api/messages?limit=100", headers=_auth(TOKEN_P1))
        assert max_ok.status_code == 200
        assert len(max_ok.json()["items"]) == 60

        over_limit = client.get("/api/messages?limit=101", headers=_auth(TOKEN_P1))
        assert over_limit.status_code == 422


def test_message_validation_rejects_empty_whitespace_too_long_and_unknown_type(
    tmp_path: Path,
) -> None:
    db_path = tmp_path / "validation.db"
    with TestClient(create_app(_make_settings(db_path))) as client:
        # Empty content
        assert (
            client.post("/api/messages", json={"content": ""}, headers=_auth(TOKEN_P1)).status_code
            == 422
        )
        # Whitespace-only content
        assert (
            client.post(
                "/api/messages",
                json={"content": "   \n\t  "},
                headers=_auth(TOKEN_P1),
            ).status_code
            == 422
        )
        # Max length (4000 allowed, 4001 rejected)
        exact_max = client.post(
            "/api/messages",
            json={"content": "a" * MAX_MESSAGE_LENGTH},
            headers=_auth(TOKEN_P1),
        )
        assert exact_max.status_code == 201

        too_long = client.post(
            "/api/messages",
            json={"content": "a" * (MAX_MESSAGE_LENGTH + 1)},
            headers=_auth(TOKEN_P1),
        )
        assert too_long.status_code == 422

        # Unknown message type
        unknown_type = client.post(
            "/api/messages",
            json={"content": "hi", "message_type": "image"},
            headers=_auth(TOKEN_P1),
        )
        assert unknown_type.status_code == 422

        # Reject arbitrary sender_id in request body
        spoof_sender = client.post(
            "/api/messages",
            json={"content": "hi", "sender_id": "fake-id"},
            headers=_auth(TOKEN_P1),
        )
        assert spoof_sender.status_code == 422

        # Also validate service-layer enforcement directly
        with client.app.state.session_factory() as db:
            p1 = db.execute(
                select(Participant).where(
                    Participant.token_hash == hash_credential(TOKEN_P1)
                )
            ).scalar_one()
            with pytest.raises(AppException) as exc_info:
                MessagingService.create_message(
                    db,
                    sender=p1,
                    content="   ",
                )
            assert exc_info.value.status_code == 422


def test_credential_rejection_and_participant_isolation(tmp_path: Path) -> None:
    db_path = tmp_path / "auth_isolation.db"
    with TestClient(create_app(_make_settings(db_path))) as client:
        # Missing credentials
        assert client.get("/api/messages").status_code == 401
        assert client.post("/api/messages", json={"content": "hi"}).status_code == 401
        assert client.get("/api/participants").status_code == 401

        # Invalid credentials
        assert (
            client.get("/api/messages", headers=_auth("wrong-token")).status_code
            == 401
        )

        # Participant list exposes only room participants and zero secrets
        participants_resp = client.get("/api/participants", headers=_auth(TOKEN_P1))
        assert participants_resp.status_code == 200
        p_payload = participants_resp.json()
        assert len(p_payload["participants"]) == 2
        serialized = participants_resp.text
        assert TOKEN_P1 not in serialized
        assert TOKEN_P2 not in serialized
        assert "token_hash" not in serialized

        # Participant 1 creates a message; Participant 2 cannot delete it
        msg = client.post(
            "/api/messages",
            json={"content": "From Alice"},
            headers=_auth(TOKEN_P1),
        ).json()
        forbidden_delete = client.delete(
            f"/api/messages/{msg['id']}",
            headers=_auth(TOKEN_P2),
        )
        assert forbidden_delete.status_code == 403


def test_inactive_participant_cannot_send_or_read(tmp_path: Path) -> None:
    db_path = tmp_path / "inactive.db"
    with TestClient(create_app(_make_settings(db_path))) as client:
        with client.app.state.session_factory() as db:
            p2 = db.execute(
                select(Participant).where(
                    Participant.token_hash == hash_credential(TOKEN_P2)
                )
            ).scalar_one()
            p2.is_active = False
            db.commit()

        assert (
            client.post(
                "/api/messages",
                json={"content": "Blocked"},
                headers=_auth(TOKEN_P2),
            ).status_code
            == 403
        )
        assert (
            client.get("/api/messages", headers=_auth(TOKEN_P2)).status_code == 403
        )


def test_cross_room_access_prevention(tmp_path: Path) -> None:
    db_path = tmp_path / "cross_room.db"
    with TestClient(create_app(_make_settings(db_path))) as client:
        # Provision a separate second room & participant in DB
        with client.app.state.session_factory() as db:
            room_b = Room(name="Other Private Room", is_active=True)
            db.add(room_b)
            db.flush()
            other_participant = Participant(
                room_id=room_b.id,
                display_name="Intruder",
                token_hash=hash_credential(TOKEN_OTHER_ROOM),
                is_active=True,
            )
            db.add(other_participant)
            db.flush()
            other_msg = Message(
                room_id=room_b.id,
                sender_id=other_participant.id,
                content="Room B secret",
                message_type="text",
            )
            db.add(other_msg)
            db.commit()
            other_msg_id = other_msg.id
            room_b_id = room_b.id

        # Room A participant creates a message in Room A
        room_a_msg = client.post(
            "/api/messages",
            json={"content": "Room A secret"},
            headers=_auth(TOKEN_P1),
        ).json()

        # Room A participant cannot see Room B messages or participants
        list_a = client.get("/api/messages", headers=_auth(TOKEN_P1)).json()
        assert [m["content"] for m in list_a["items"]] == ["Room A secret"]

        participants_a = client.get("/api/participants", headers=_auth(TOKEN_P1)).json()
        assert participants_a["room_id"] != room_b_id
        assert all(p["room_id"] != room_b_id for p in participants_a["participants"])

        # Room B participant cannot read, paginate with, or delete Room A message
        assert (
            client.get(
                f"/api/messages/{room_a_msg['id']}",
                headers=_auth(TOKEN_OTHER_ROOM),
            ).status_code
            == 404
        )
        assert (
            client.delete(
                f"/api/messages/{room_a_msg['id']}",
                headers=_auth(TOKEN_OTHER_ROOM),
            ).status_code
            == 404
        )
        assert (
            client.get(
                f"/api/messages?before={room_a_msg['id']}",
                headers=_auth(TOKEN_OTHER_ROOM),
            ).status_code
            == 404
        )

        # Room A participant cannot read or delete Room B message
        assert (
            client.get(
                f"/api/messages/{other_msg_id}",
                headers=_auth(TOKEN_P1),
            ).status_code
            == 404
        )
        assert (
            client.delete(
                f"/api/messages/{other_msg_id}",
                headers=_auth(TOKEN_P1),
            ).status_code
            == 404
        )


def test_soft_deletion_and_persistence_across_reconnection(tmp_path: Path) -> None:
    db_path = tmp_path / "persistence.db"
    settings = _make_settings(db_path)

    with TestClient(create_app(settings)) as client:
        keep_msg = client.post(
            "/api/messages",
            json={"content": "Persistent hello"},
            headers=_auth(TOKEN_P1),
        ).json()
        del_msg = client.post(
            "/api/messages",
            json={"content": "Delete me gently"},
            headers=_auth(TOKEN_P1),
        ).json()

        deleted = client.delete(
            f"/api/messages/{del_msg['id']}",
            headers=_auth(TOKEN_P1),
        )
        assert deleted.status_code == 200
        deleted_body = deleted.json()
        assert deleted_body["is_deleted"] is True
        assert deleted_body["content"] is None
        assert deleted_body["updated_at"] is not None

        # GET /api/messages must not return soft-deleted message content
        history = client.get("/api/messages", headers=_auth(TOKEN_P2)).json()
        assert [m["content"] for m in history["items"]] == ["Persistent hello"]

        # GET /api/messages/{id} also hides soft-deleted content
        single = client.get(
            f"/api/messages/{del_msg['id']}",
            headers=_auth(TOKEN_P2),
        ).json()
        assert single["is_deleted"] is True
        assert single["content"] is None

    # Reconnect with a brand-new app & engine pointing to the same SQLite file
    with TestClient(create_app(settings)) as reconnected_client:
        health = reconnected_client.get("/api/health")
        assert health.status_code == 200
        assert health.json()["database"] == "connected"

        history_after_restart = reconnected_client.get(
            "/api/messages",
            headers=_auth(TOKEN_P2),
        ).json()
        assert [m["id"] for m in history_after_restart["items"]] == [keep_msg["id"]]
        assert history_after_restart["items"][0]["content"] == "Persistent hello"

        # Soft-deleted record still exists in SQLite (not permanently removed)
        with reconnected_client.app.state.session_factory() as db:
            persisted_deleted = db.execute(
                select(Message).where(Message.id == del_msg["id"])
            ).scalar_one_or_none()
            assert persisted_deleted is not None
            assert persisted_deleted.is_deleted is True


def test_openapi_documents_endpoints_and_bearer_auth(tmp_path: Path) -> None:
    db_path = tmp_path / "openapi.db"
    with TestClient(create_app(_make_settings(db_path))) as client:
        schema = client.get("/openapi.json").json()

    paths = schema["paths"]
    assert "/api/health" in paths
    assert "/api/messages" in paths
    assert "/api/messages/{message_id}" in paths
    assert "/api/participants" in paths
    assert "ParticipantBearerAuth" in schema["components"]["securitySchemes"]
