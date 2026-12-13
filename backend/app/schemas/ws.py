"""Pydantic schemas and builders for WebSocket JSON events."""

from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field


class WsEnvelope(BaseModel):
    """Top-level WebSocket event envelope (`type` + `payload`)."""

    model_config = ConfigDict(extra="forbid")

    type: str = Field(..., min_length=1)
    payload: dict[str, Any] = Field(default_factory=dict)


class WsAuthenticatePayload(BaseModel):
    """Payload for client `authenticate` handshake event."""

    model_config = ConfigDict(extra="forbid")

    token: str = Field(..., min_length=1)


class WsSendMessagePayload(BaseModel):
    """Payload for client `send_message` event."""

    model_config = ConfigDict(extra="forbid")

    content: str
    message_type: str = "text"
    client_message_id: str | None = Field(default=None, max_length=128)


class WsDeleteMessagePayload(BaseModel):
    """Payload for client `delete_message` event."""

    model_config = ConfigDict(extra="forbid")

    message_id: str = Field(..., min_length=1, max_length=64)


class WsPingPayload(BaseModel):
    """Payload for client `ping` heartbeat event."""

    model_config = ConfigDict(extra="forbid")


ServerEventType = Literal[
    "authenticated",
    "authentication_failed",
    "new_message",
    "message_deleted",
    "presence_update",
    "pong",
    "error",
]


def build_ws_event(event_type: ServerEventType, payload: dict[str, Any]) -> dict[str, Any]:
    """Construct a consistent JSON-serializable server WebSocket event."""
    return {
        "type": event_type,
        "payload": payload,
    }
