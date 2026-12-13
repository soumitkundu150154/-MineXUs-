"""Message ORM model."""

from datetime import datetime
from typing import TYPE_CHECKING
from uuid import uuid4

from sqlalchemy import Boolean, CheckConstraint, ForeignKey, Index, String, Text
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base
from app.models.types import UTCDateTime, utc_now

if TYPE_CHECKING:
    from app.models.participant import Participant
    from app.models.room import Room

MAX_MESSAGE_LENGTH = 4000
ALLOWED_MESSAGE_TYPES = ("text",)


class Message(Base):
    """Represents a persisted chat message within a room."""

    __tablename__ = "messages"
    __table_args__ = (
        CheckConstraint(
            "length(trim(content)) > 0",
            name="ck_messages_content_not_blank",
        ),
        CheckConstraint(
            f"length(content) <= {MAX_MESSAGE_LENGTH}",
            name="ck_messages_content_max_length",
        ),
        CheckConstraint(
            "message_type IN ('text')",
            name="ck_messages_valid_type",
        ),
        Index(
            "ix_messages_room_created_id",
            "room_id",
            "created_at",
            "id",
        ),
        Index(
            "ix_messages_room_deleted_created",
            "room_id",
            "is_deleted",
            "created_at",
        ),
    )

    id: Mapped[str] = mapped_column(
        String(36),
        primary_key=True,
        default=lambda: str(uuid4()),
    )
    room_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("rooms.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    sender_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("participants.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    content: Mapped[str] = mapped_column(Text, nullable=False)
    message_type: Mapped[str] = mapped_column(
        String(32),
        nullable=False,
        default="text",
    )
    created_at: Mapped[datetime] = mapped_column(
        UTCDateTime(),
        nullable=False,
        default=utc_now,
    )
    updated_at: Mapped[datetime | None] = mapped_column(
        UTCDateTime(),
        nullable=True,
        default=None,
    )
    is_deleted: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=False,
    )

    room: Mapped["Room"] = relationship(back_populates="messages")
    sender: Mapped["Participant"] = relationship(back_populates="messages")
