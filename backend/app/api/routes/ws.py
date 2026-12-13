"""Authenticated WebSocket route for real-time two-participant messaging."""

import asyncio
from datetime import datetime, timezone
import json
import logging
from typing import Any

from fastapi import APIRouter, WebSocket, WebSocketDisconnect, status
from fastapi.encoders import jsonable_encoder
from pydantic import ValidationError
from sqlalchemy.orm import Session, sessionmaker

from app.api.deps import authenticate_participant_token
from app.core.config import Settings
from app.core.exceptions import AppException
from app.models import Participant
from app.schemas.message import MessageResponse
from app.schemas.participant import ParticipantResponse
from app.schemas.ws import (
    WsAuthenticatePayload,
    WsDeleteMessagePayload,
    WsEnvelope,
    WsPingPayload,
    WsSendMessagePayload,
    build_ws_event,
)
from app.services.messaging_service import MessagingService
from app.services.ws_manager import ConnectionManager

logger = logging.getLogger(__name__)

router = APIRouter(tags=["websocket"])

WS_POLICY_VIOLATION = status.WS_1008_POLICY_VIOLATION


async def _fail_auth_and_close(
    websocket: WebSocket,
    *,
    code: str,
    message: str,
) -> None:
    try:
        await websocket.send_json(
            build_ws_event(
                "authentication_failed",
                {"code": code, "message": message},
            )
        )
    except Exception:
        pass
    try:
        await websocket.close(code=WS_POLICY_VIOLATION, reason=code)
    except Exception:
        pass


@router.websocket("/ws")
async def websocket_endpoint(websocket: WebSocket) -> None:
    """Real-time WebSocket endpoint with origin validation and first-message auth."""
    settings: Settings = websocket.app.state.settings
    session_factory: sessionmaker[Session] = websocket.app.state.session_factory
    ws_manager: ConnectionManager = websocket.app.state.ws_manager

    # Validate WebSocket Origin header against trusted frontend origins
    origin = websocket.headers.get("origin")
    if not settings.is_ws_origin_allowed(origin):
        logger.warning("Rejected WebSocket connection due to untrusted origin.")
        await websocket.accept()
        await _fail_auth_and_close(
            websocket,
            code="invalid_origin",
            message="WebSocket origin is not allowed.",
        )
        return

    # Never accept secret credentials in URL query parameters
    if "token" in websocket.query_params:
        logger.warning("Rejected WebSocket connection attempting query-string token.")
        await websocket.accept()
        await _fail_auth_and_close(
            websocket,
            code="query_token_forbidden",
            message="Credentials must be sent in the first WebSocket message, not the URL.",
        )
        return

    await websocket.accept()

    participant = await _perform_auth_handshake(
        websocket=websocket,
        settings=settings,
        session_factory=session_factory,
    )
    if participant is None:
        return

    room_id = participant.room_id
    participant_id = participant.id

    with session_factory() as db:
        room, room_participants = MessagingService.list_room_participants(
            db,
            participant=participant,
        )

    accepted, became_online, online_ids = await ws_manager.connect(
        websocket,
        room_id=room_id,
        participant_id=participant_id,
    )
    if not accepted:
        logger.warning(
            "Rejected WebSocket due to connection limit room=%s participant=%s",
            room_id,
            participant_id,
        )
        await _fail_auth_and_close(
            websocket,
            code="connection_limit_exceeded",
            message="Maximum concurrent connections exceeded for this participant.",
        )
        return

    try:
        await ws_manager.send_json(
            websocket,
            build_ws_event(
                "authenticated",
                {
                    "participant": jsonable_encoder(
                        ParticipantResponse.model_validate(participant)
                    ),
                    "room": {
                        "id": room.id,
                        "name": room.name,
                    },
                    "participants": jsonable_encoder(
                        [
                            ParticipantResponse.model_validate(p)
                            for p in room_participants
                        ]
                    ),
                    "online_participant_ids": online_ids,
                },
            ),
        )

        if became_online:
            await ws_manager.broadcast_to_room(
                room_id,
                build_ws_event(
                    "presence_update",
                    {
                        "room_id": room_id,
                        "participant_id": participant_id,
                        "is_online": True,
                        "online_participant_ids": online_ids,
                    },
                ),
                exclude_websocket=websocket,
            )

        await _handle_authenticated_loop(
            websocket=websocket,
            participant=participant,
            settings=settings,
            session_factory=session_factory,
            ws_manager=ws_manager,
        )
    except WebSocketDisconnect:
        pass
    except Exception:
        logger.exception(
            "Unexpected error in WebSocket loop for participant=%s",
            participant_id,
        )
    finally:
        became_offline, remaining_online_ids = await ws_manager.disconnect(
            websocket,
            room_id=room_id,
            participant_id=participant_id,
        )
        if became_offline:
            await ws_manager.broadcast_to_room(
                room_id,
                build_ws_event(
                    "presence_update",
                    {
                        "room_id": room_id,
                        "participant_id": participant_id,
                        "is_online": False,
                        "online_participant_ids": remaining_online_ids,
                    },
                ),
            )


async def _perform_auth_handshake(
    *,
    websocket: WebSocket,
    settings: Settings,
    session_factory: sessionmaker[Session],
) -> Participant | None:
    """Wait for and validate the first-message `authenticate` JSON frame."""
    try:
        raw_text = await asyncio.wait_for(
            websocket.receive_text(),
            timeout=settings.ws_auth_timeout_seconds,
        )
    except TimeoutError:
        logger.info("WebSocket authentication timed out.")
        await _fail_auth_and_close(
            websocket,
            code="authentication_timeout",
            message="Authentication timed out.",
        )
        return None
    except WebSocketDisconnect:
        return None
    except Exception:
        await _fail_auth_and_close(
            websocket,
            code="invalid_auth_frame",
            message="Invalid authentication message.",
        )
        return None

    if len(raw_text.encode("utf-8")) > settings.ws_max_payload_bytes:
        logger.warning("Rejected oversized WebSocket authentication payload.")
        await _fail_auth_and_close(
            websocket,
            code="payload_too_large",
            message="Authentication payload exceeds maximum allowed size.",
        )
        return None

    try:
        raw_json = json.loads(raw_text)
        envelope = WsEnvelope.model_validate(raw_json)
        if envelope.type != "authenticate":
            await _fail_auth_and_close(
                websocket,
                code="authentication_required",
                message="First WebSocket event must be 'authenticate'.",
            )
            return None
        auth_payload = WsAuthenticatePayload.model_validate(envelope.payload)
    except (json.JSONDecodeError, ValidationError):
        await _fail_auth_and_close(
            websocket,
            code="malformed_auth_payload",
            message="Malformed authentication payload.",
        )
        return None

    try:
        with session_factory() as db:
            participant = authenticate_participant_token(auth_payload.token, db)
            logger.info(
                "WebSocket authenticated participant=%s room=%s",
                participant.id,
                participant.room_id,
            )
            return participant
    except AppException as exc:
        logger.warning("WebSocket authentication failed code=%s", exc.code)
        await _fail_auth_and_close(
            websocket,
            code=exc.code,
            message=exc.message,
        )
        return None


async def _handle_authenticated_loop(
    *,
    websocket: WebSocket,
    participant: Participant,
    settings: Settings,
    session_factory: sessionmaker[Session],
    ws_manager: ConnectionManager,
) -> None:
    """Process authenticated client events with payload size and error-burst bounds."""
    invalid_event_streak = 0

    while True:
        raw_text = await websocket.receive_text()

        if len(raw_text.encode("utf-8")) > settings.ws_max_payload_bytes:
            invalid_event_streak += 1
            await _send_ws_error(
                ws_manager,
                websocket,
                code="payload_too_large",
                message=(
                    f"WebSocket payload exceeds {settings.ws_max_payload_bytes} bytes."
                ),
            )
            if await _close_if_abusive(
                ws_manager,
                websocket,
                invalid_event_streak,
                settings.ws_max_invalid_events,
                participant.id,
            ):
                return
            continue

        try:
            raw_json = json.loads(raw_text)
            envelope = WsEnvelope.model_validate(raw_json)
        except (json.JSONDecodeError, ValidationError):
            invalid_event_streak += 1
            await _send_ws_error(
                ws_manager,
                websocket,
                code="malformed_event",
                message="Event must be valid JSON with 'type' and 'payload'.",
            )
            if await _close_if_abusive(
                ws_manager,
                websocket,
                invalid_event_streak,
                settings.ws_max_invalid_events,
                participant.id,
            ):
                return
            continue

        event_type = envelope.type
        payload = envelope.payload

        if event_type == "ping":
            try:
                WsPingPayload.model_validate(payload)
            except ValidationError:
                invalid_event_streak += 1
                await _send_ws_error(
                    ws_manager,
                    websocket,
                    code="invalid_payload",
                    message="Invalid ping payload.",
                )
                if await _close_if_abusive(
                    ws_manager,
                    websocket,
                    invalid_event_streak,
                    settings.ws_max_invalid_events,
                    participant.id,
                ):
                    return
                continue
            invalid_event_streak = 0
            await ws_manager.send_json(
                websocket,
                build_ws_event(
                    "pong",
                    {"timestamp": datetime.now(timezone.utc).isoformat()},
                ),
            )
        elif event_type == "send_message":
            invalid_event_streak = 0
            await _handle_send_message(
                websocket=websocket,
                participant=participant,
                payload=payload,
                session_factory=session_factory,
                ws_manager=ws_manager,
            )
        elif event_type == "delete_message":
            invalid_event_streak = 0
            await _handle_delete_message(
                websocket=websocket,
                participant=participant,
                payload=payload,
                session_factory=session_factory,
                ws_manager=ws_manager,
            )
        else:
            invalid_event_streak += 1
            await _send_ws_error(
                ws_manager,
                websocket,
                code="unsupported_event_type",
                message=f"Unsupported WebSocket event type '{event_type}'.",
            )
            if await _close_if_abusive(
                ws_manager,
                websocket,
                invalid_event_streak,
                settings.ws_max_invalid_events,
                participant.id,
            ):
                return


async def _close_if_abusive(
    ws_manager: ConnectionManager,
    websocket: WebSocket,
    streak: int,
    max_invalid_events: int,
    participant_id: str,
) -> bool:
    if streak < max_invalid_events:
        return False
    logger.warning(
        "Closing WebSocket after %d invalid events participant=%s",
        streak,
        participant_id,
    )
    await _send_ws_error(
        ws_manager,
        websocket,
        code="too_many_invalid_events",
        message="Connection closed due to repeated invalid events.",
    )
    try:
        await websocket.close(code=WS_POLICY_VIOLATION, reason="too_many_invalid_events")
    except Exception:
        pass
    return True


async def _handle_send_message(
    *,
    websocket: WebSocket,
    participant: Participant,
    payload: dict[str, Any],
    session_factory: sessionmaker[Session],
    ws_manager: ConnectionManager,
) -> None:
    try:
        parsed = WsSendMessagePayload.model_validate(payload)
    except ValidationError:
        await _send_ws_error(
            ws_manager,
            websocket,
            code="invalid_payload",
            message="Invalid send_message payload.",
        )
        return

    try:
        with session_factory() as db:
            persisted = MessagingService.create_message(
                db,
                sender=participant,
                content=parsed.content,
                message_type=parsed.message_type,
            )
    except AppException as exc:
        await _send_ws_error(
            ws_manager,
            websocket,
            code=exc.code,
            message=exc.message,
        )
        return

    serialized = jsonable_encoder(MessageResponse.from_orm_safe(persisted))

    # Send acknowledgement with optional client_message_id to the originating socket
    ack_payload: dict[str, Any] = {"message": serialized}
    if parsed.client_message_id is not None:
        ack_payload["client_message_id"] = parsed.client_message_id
    await ws_manager.send_json(websocket, build_ws_event("new_message", ack_payload))

    # Broadcast persisted message to all other sockets in the same room
    await ws_manager.broadcast_to_room(
        participant.room_id,
        build_ws_event("new_message", {"message": serialized}),
        exclude_websocket=websocket,
    )


async def _handle_delete_message(
    *,
    websocket: WebSocket,
    participant: Participant,
    payload: dict[str, Any],
    session_factory: sessionmaker[Session],
    ws_manager: ConnectionManager,
) -> None:
    try:
        parsed = WsDeleteMessagePayload.model_validate(payload)
    except ValidationError:
        await _send_ws_error(
            ws_manager,
            websocket,
            code="invalid_payload",
            message="Invalid delete_message payload.",
        )
        return

    try:
        with session_factory() as db:
            deleted = MessagingService.soft_delete_message(
                db,
                participant=participant,
                message_id=parsed.message_id,
            )
    except AppException as exc:
        await _send_ws_error(
            ws_manager,
            websocket,
            code=exc.code,
            message=exc.message,
        )
        return

    serialized = jsonable_encoder(MessageResponse.from_orm_safe(deleted))
    await ws_manager.broadcast_to_room(
        participant.room_id,
        build_ws_event("message_deleted", {"message": serialized}),
    )


async def _send_ws_error(
    ws_manager: ConnectionManager,
    websocket: WebSocket,
    *,
    code: str,
    message: str,
) -> None:
    await ws_manager.send_json(
        websocket,
        build_ws_event("error", {"code": code, "message": message}),
    )
