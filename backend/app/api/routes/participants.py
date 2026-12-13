"""REST route handlers for room participants."""

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.api.deps import get_current_participant
from app.db.session import get_db
from app.models import Participant
from app.schemas.error import COMMON_AUTH_RESPONSES
from app.schemas.participant import ParticipantListResponse, ParticipantResponse
from app.services.messaging_service import MessagingService

router = APIRouter(prefix="/participants", tags=["participants"])


@router.get(
    "",
    response_model=ParticipantListResponse,
    summary="List participants in the authorized room",
    responses=COMMON_AUTH_RESPONSES,
)
def list_participants(
    current_participant: Participant = Depends(get_current_participant),
    db: Session = Depends(get_db),
) -> ParticipantListResponse:
    """Return the two participants belonging to the authenticated participant's room."""
    room, participants = MessagingService.list_room_participants(
        db,
        participant=current_participant,
    )
    return ParticipantListResponse(
        room_id=room.id,
        room_name=room.name,
        current_participant_id=current_participant.id,
        participants=[
            ParticipantResponse.model_validate(item) for item in participants
        ],
    )
