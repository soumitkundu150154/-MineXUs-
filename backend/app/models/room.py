"""Room ORM model."""

from datetime import datetime
from typing import TYPE_CHECKING
from uuid import uuid4

from sqlalchemy import Boolean, String
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base
from app.models.types import UTCDateTime, utc_now

if TYPE_CHECKING:
    from app.models.message import Message
    from app.models.participant import Participant


class Room(Base):
    """Represents a private conversation room shared by two participants."""

    __tablename__ = "rooms"

    id: Mapped[str] = mapped_column(
        String(36),
        primary_key=True,
        default=lambda: str(uuid4()),
    )
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        UTCDateTime(),
        nullable=False,
        default=utc_now,
    )
    is_active: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=True,
    )

    participants: Mapped[list["Participant"]] = relationship(
        back_populates="room",
        cascade="all, delete-orphan",
        order_by="Participant.created_at",
    )
    messages: Mapped[list["Message"]] = relationship(
        back_populates="room",
        cascade="all, delete-orphan",
        order_by="Message.created_at",
    )
