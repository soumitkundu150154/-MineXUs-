"""REST route handlers for room messaging."""

from fastapi import APIRouter, Depends, Query, Request, status
from fastapi.encoders import jsonable_encoder
from sqlalchemy.orm import Session

from app.api.deps import get_current_participant
from app.db.session import get_db
from app.models import Participant
from app.schemas.error import COMMON_AUTH_RESPONSES, ErrorResponse
from app.schemas.message import (
    MessageCreate,
    MessageListResponse,
    MessageResponse,
)
from app.schemas.ws import build_ws_event
from app.services.messaging_service import (
    DEFAULT_PAGE_SIZE,
    MAX_PAGE_SIZE,
    MessagingService,
)
from app.services.ws_manager import ConnectionManager

router = APIRouter(prefix="/messages", tags=["messages"])


@router.post(
    "",
    response_model=MessageResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Send a message to the private room",
    responses={
        **COMMON_AUTH_RESPONSES,
        422: {
            "model": ErrorResponse,
            "description": "Invalid message content, length, or message_type.",
        },
    },
)
async def create_message(
    request: Request,
    payload: MessageCreate,
    current_participant: Participant = Depends(get_current_participant),
    db: Session = Depends(get_db),
) -> MessageResponse:
    """Create a new message authored by the backend-authenticated participant."""
    message = MessagingService.create_message(
        db,
        sender=current_participant,
        content=payload.content,
        message_type=payload.message_type,
    )
    response = MessageResponse.from_orm_safe(message)
    ws_manager: ConnectionManager | None = getattr(
        request.app.state, "ws_manager", None
    )
    if ws_manager is not None:
        await ws_manager.broadcast_to_room(
            current_participant.room_id,
            build_ws_event("new_message", {"message": jsonable_encoder(response)}),
        )
    return response


@router.get(
    "",
    response_model=MessageListResponse,
    summary="List room messages in chronological order",
    responses={
        **COMMON_AUTH_RESPONSES,
        404: {
            "model": ErrorResponse,
            "description": "Pagination cursor / before reference not found in room.",
        },
        422: {
            "model": ErrorResponse,
            "description": "Invalid pagination parameters.",
        },
    },
)
def list_messages(
    limit: int = Query(
        default=DEFAULT_PAGE_SIZE,
        ge=1,
        le=MAX_PAGE_SIZE,
        description=(
            f"Maximum number of messages to return (default {DEFAULT_PAGE_SIZE}, "
            f"max {MAX_PAGE_SIZE})."
        ),
    ),
    before: str | None = Query(
        default=None,
        description=(
            "Message ID or UTC ISO-8601 timestamp; returns messages strictly older "
            "than this reference."
        ),
    ),
    cursor: str | None = Query(
        default=None,
        description="Alias for `before` to retrieve older messages.",
    ),
    current_participant: Participant = Depends(get_current_participant),
    db: Session = Depends(get_db),
) -> MessageListResponse:
    """Return active messages for the authenticated participant's room chronologically."""
    effective_before = before if before is not None else cursor
    messages, has_more, next_cursor = MessagingService.list_messages(
        db,
        participant=current_participant,
        limit=limit,
        before=effective_before,
    )
    return MessageListResponse(
        items=[MessageResponse.from_orm_safe(item) for item in messages],
        limit=limit,
        has_more=has_more,
        next_cursor=next_cursor,
    )


@router.get(
    "/{message_id}",
    response_model=MessageResponse,
    summary="Retrieve a single room message",
    responses={
        **COMMON_AUTH_RESPONSES,
        404: {
            "model": ErrorResponse,
            "description": "Message not found in the authorized room.",
        },
    },
)
def get_message(
    message_id: str,
    current_participant: Participant = Depends(get_current_participant),
    db: Session = Depends(get_db),
) -> MessageResponse:
    """Retrieve one message belonging to the authenticated participant's room."""
    message = MessagingService.get_message(
        db,
        participant=current_participant,
        message_id=message_id,
    )
    return MessageResponse.from_orm_safe(message)


@router.delete(
    "/{message_id}",
    response_model=MessageResponse,
    summary="Soft-delete a message",
    responses={
        **COMMON_AUTH_RESPONSES,
        404: {
            "model": ErrorResponse,
            "description": "Message not found in the authorized room.",
        },
    },
)
async def delete_message(
    request: Request,
    message_id: str,
    current_participant: Participant = Depends(get_current_participant),
    db: Session = Depends(get_db),
) -> MessageResponse:
    """Soft-delete a message authored by the authenticated participant."""
    message = MessagingService.soft_delete_message(
        db,
        participant=current_participant,
        message_id=message_id,
    )
    response = MessageResponse.from_orm_safe(message)
    ws_manager: ConnectionManager | None = getattr(
        request.app.state, "ws_manager", None
    )
    if ws_manager is not None:
        await ws_manager.broadcast_to_room(
            current_participant.room_id,
            build_ws_event("message_deleted", {"message": jsonable_encoder(response)}),
        )
    return response
