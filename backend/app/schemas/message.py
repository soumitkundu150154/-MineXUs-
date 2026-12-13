"""Pydantic request and response schemas for messaging endpoints."""

from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.models import ALLOWED_MESSAGE_TYPES, MAX_MESSAGE_LENGTH, Message


class MessageCreate(BaseModel):
    """Payload to create a new message in the authenticated participant's room."""

    model_config = ConfigDict(extra="forbid")

    content: str = Field(
        ...,
        min_length=1,
        max_length=MAX_MESSAGE_LENGTH,
        description=(
            f"Text message content (1-{MAX_MESSAGE_LENGTH} characters; "
            "whitespace-only strings are rejected)."
        ),
        examples=["Hello! ❤️"],
    )
    message_type: str = Field(
        default="text",
        description="Message type. Only 'text' is supported.",
        examples=["text"],
    )

    @field_validator("content")
    @classmethod
    def content_must_not_be_whitespace(cls, value: str) -> str:
        if not value.strip():
            raise ValueError("Message content cannot be empty or whitespace only.")
        return value

    @field_validator("message_type")
    @classmethod
    def message_type_must_be_supported(cls, value: str) -> str:
        if value not in ALLOWED_MESSAGE_TYPES:
            raise ValueError(
                f"Unsupported message type '{value}'. "
                f"Allowed types: {', '.join(ALLOWED_MESSAGE_TYPES)}."
            )
        return value


class MessageResponse(BaseModel):
    """Persisted message representation."""

    model_config = ConfigDict(from_attributes=True)

    id: str = Field(..., description="Message UUID.")
    room_id: str = Field(..., description="Room UUID.")
    sender_id: str = Field(..., description="Authenticated sender participant UUID.")
    content: str | None = Field(
        ...,
        description="Message text, or null when the message has been soft-deleted.",
    )
    message_type: str = Field(..., description="Message type.")
    created_at: datetime = Field(..., description="UTC creation timestamp.")
    updated_at: datetime | None = Field(
        default=None,
        description="UTC timestamp of last update (e.g., soft deletion).",
    )
    is_deleted: bool = Field(..., description="Soft-deletion flag.")

    @classmethod
    def from_orm_safe(cls, message: Message) -> "MessageResponse":
        """Serialize a [Message] while redacting soft-deleted content."""
        return cls(
            id=message.id,
            room_id=message.room_id,
            sender_id=message.sender_id,
            content=None if message.is_deleted else message.content,
            message_type=message.message_type,
            created_at=message.created_at,
            updated_at=message.updated_at,
            is_deleted=message.is_deleted,
        )


class MessageListResponse(BaseModel):
    """Chronologically ordered page of room messages."""

    items: list[MessageResponse] = Field(
        ...,
        description="Active messages ordered chronologically (oldest to newest).",
    )
    limit: int = Field(..., description="Requested page size.")
    has_more: bool = Field(
        ...,
        description="True when older messages exist before the earliest returned item.",
    )
    next_cursor: str | None = Field(
        default=None,
        description="Message ID cursor to pass as `before` or `cursor` for older messages.",
    )
