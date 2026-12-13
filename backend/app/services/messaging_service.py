"""Service layer for room-scoped messaging, validation, and soft deletion."""

from datetime import datetime, timezone
import logging

from fastapi import status
from sqlalchemy import and_, literal_column, or_, select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.core.exceptions import AppException
from app.models import (
    ALLOWED_MESSAGE_TYPES,
    MAX_MESSAGE_LENGTH,
    Message,
    Participant,
    Room,
)
from app.models.types import utc_now

logger = logging.getLogger(__name__)

DEFAULT_PAGE_SIZE = 50
MAX_PAGE_SIZE = 100


class MessagingService:
    """Encapsulates all database operations and business validation for messaging."""

    @staticmethod
    def validate_message_content(content: str) -> str:
        """Validate non-empty, non-whitespace content within maximum character limits."""
        if not isinstance(content, str) or not content.strip():
            raise AppException(
                message="Message content cannot be empty or whitespace only.",
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                code="invalid_message_content",
            )

        if len(content) > MAX_MESSAGE_LENGTH:
            raise AppException(
                message=f"Message content cannot exceed {MAX_MESSAGE_LENGTH} characters.",
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                code="message_too_long",
            )

        return content

    @staticmethod
    def validate_message_type(message_type: str) -> str:
        """Validate that the requested message_type is supported."""
        if message_type not in ALLOWED_MESSAGE_TYPES:
            raise AppException(
                message=(
                    f"Unsupported message type '{message_type}'. "
                    f"Allowed types: {', '.join(ALLOWED_MESSAGE_TYPES)}."
                ),
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                code="invalid_message_type",
            )
        return message_type

    @staticmethod
    def validate_active_membership(db: Session, participant: Participant) -> Room:
        """Verify participant and target room are active and consistent."""
        if not participant.is_active:
            raise AppException(
                message="Inactive participants cannot perform messaging actions.",
                status_code=status.HTTP_403_FORBIDDEN,
                code="participant_inactive",
            )

        room = db.execute(
            select(Room).where(Room.id == participant.room_id)
        ).scalar_one_or_none()

        if room is None or not room.is_active:
            raise AppException(
                message="Target conversation room is unavailable or inactive.",
                status_code=status.HTTP_403_FORBIDDEN,
                code="room_inactive",
            )

        return room

    @classmethod
    def create_message(
        cls,
        db: Session,
        *,
        sender: Participant,
        content: str,
        message_type: str = "text",
    ) -> Message:
        """Validate and persist a new message authored by [sender]."""
        cls.validate_message_content(content)
        cls.validate_message_type(message_type)

        try:
            cls.validate_active_membership(db, sender)
            message = Message(
                room_id=sender.room_id,
                sender_id=sender.id,
                content=content,
                message_type=message_type,
            )
            db.add(message)
            db.commit()
            db.refresh(message)
            return message
        except AppException:
            db.rollback()
            raise
        except SQLAlchemyError as exc:
            db.rollback()
            logger.exception("Database error while creating message.")
            raise AppException(
                message="Failed to persist message due to a database error.",
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                code="database_error",
            ) from exc

    @classmethod
    def list_messages(
        cls,
        db: Session,
        *,
        participant: Participant,
        limit: int = DEFAULT_PAGE_SIZE,
        before: str | None = None,
    ) -> tuple[list[Message], bool, str | None]:
        """Return active room messages in chronological order with cursor pagination."""
        if limit < 1 or limit > MAX_PAGE_SIZE:
            raise AppException(
                message=f"Limit must be between 1 and {MAX_PAGE_SIZE}.",
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                code="invalid_pagination_limit",
            )

        try:
            cls.validate_active_membership(db, participant)

            rowid_col = literal_column("rowid")
            conditions = [
                Message.room_id == participant.room_id,
                Message.is_deleted.is_(False),
            ]

            if before is not None and before.strip():
                cursor_ref = before.strip()
                cursor_row = db.execute(
                    select(Message.created_at, rowid_col)
                    .where(
                        Message.id == cursor_ref,
                        Message.room_id == participant.room_id,
                    )
                    .limit(1)
                ).first()

                if cursor_row is not None:
                    cursor_created_at, cursor_rowid = cursor_row
                    conditions.append(
                        or_(
                            Message.created_at < cursor_created_at,
                            and_(
                                Message.created_at == cursor_created_at,
                                rowid_col < cursor_rowid,
                            ),
                        )
                    )
                else:
                    cursor_dt = _parse_iso_datetime(cursor_ref)
                    if cursor_dt is None:
                        raise AppException(
                            message="Pagination cursor or 'before' reference not found in this room.",
                            status_code=status.HTTP_404_NOT_FOUND,
                            code="cursor_not_found",
                        )
                    conditions.append(Message.created_at < cursor_dt)

            rows = list(
                db.execute(
                    select(Message)
                    .where(*conditions)
                    .order_by(Message.created_at.desc(), rowid_col.desc())
                    .limit(limit + 1)
                ).scalars()
            )

            has_more = len(rows) > limit
            page_rows = rows[:limit]
            chronological = list(reversed(page_rows))
            next_cursor = chronological[0].id if has_more and chronological else None
            return chronological, has_more, next_cursor
        except AppException:
            raise
        except SQLAlchemyError as exc:
            logger.exception("Database error while listing messages.")
            raise AppException(
                message="Failed to retrieve messages due to a database error.",
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                code="database_error",
            ) from exc

    @classmethod
    def get_message(
        cls,
        db: Session,
        *,
        participant: Participant,
        message_id: str,
    ) -> Message:
        """Retrieve a single message scoped to [participant]'s room."""
        try:
            cls.validate_active_membership(db, participant)
            message = db.execute(
                select(Message).where(
                    Message.id == message_id,
                    Message.room_id == participant.room_id,
                )
            ).scalar_one_or_none()

            if message is None:
                raise AppException(
                    message="Message not found.",
                    status_code=status.HTTP_404_NOT_FOUND,
                    code="message_not_found",
                )
            return message
        except AppException:
            raise
        except SQLAlchemyError as exc:
            logger.exception("Database error while retrieving message %s.", message_id)
            raise AppException(
                message="Failed to retrieve message due to a database error.",
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                code="database_error",
            ) from exc

    @classmethod
    def soft_delete_message(
        cls,
        db: Session,
        *,
        participant: Participant,
        message_id: str,
    ) -> Message:
        """Soft-delete a message authored by [participant] inside their room."""
        try:
            cls.validate_active_membership(db, participant)
            message = db.execute(
                select(Message).where(
                    Message.id == message_id,
                    Message.room_id == participant.room_id,
                )
            ).scalar_one_or_none()

            if message is None:
                raise AppException(
                    message="Message not found.",
                    status_code=status.HTTP_404_NOT_FOUND,
                    code="message_not_found",
                )

            if message.sender_id != participant.id:
                raise AppException(
                    message="You can only delete your own messages.",
                    status_code=status.HTTP_403_FORBIDDEN,
                    code="forbidden_message_delete",
                )

            if not message.is_deleted:
                message.is_deleted = True
                message.updated_at = utc_now()
                db.commit()
                db.refresh(message)

            return message
        except AppException:
            db.rollback()
            raise
        except SQLAlchemyError as exc:
            db.rollback()
            logger.exception("Database error while soft-deleting message %s.", message_id)
            raise AppException(
                message="Failed to delete message due to a database error.",
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                code="database_error",
            ) from exc

    @classmethod
    def list_room_participants(
        cls,
        db: Session,
        *,
        participant: Participant,
    ) -> tuple[Room, list[Participant]]:
        """Return the authorized room and its two participants."""
        try:
            room = cls.validate_active_membership(db, participant)
            participants = list(
                db.execute(
                    select(Participant)
                    .where(Participant.room_id == room.id)
                    .order_by(Participant.created_at.asc())
                    .limit(2)
                ).scalars()
            )
            return room, participants
        except AppException:
            raise
        except SQLAlchemyError as exc:
            logger.exception("Database error while listing participants.")
            raise AppException(
                message="Failed to retrieve participants due to a database error.",
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                code="database_error",
            ) from exc


def _parse_iso_datetime(value: str) -> datetime | None:
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    if parsed.tzinfo is None:
        return parsed.replace(tzinfo=timezone.utc)
    return parsed.astimezone(timezone.utc)
