"""FastAPI dependencies and shared credential verification helpers."""

import hmac
import logging

from fastapi import Depends, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session, joinedload

from app.core.exceptions import AppException
from app.core.security import hash_credential
from app.db.session import get_db
from app.models import Participant

logger = logging.getLogger(__name__)

bearer_scheme = HTTPBearer(
    auto_error=False,
    scheme_name="ParticipantBearerAuth",
    description="Secret Bearer token assigned to one of the two room participants.",
)


def authenticate_participant_token(raw_token: str, db: Session) -> Participant:
    """Verify a raw participant credential token and return the active [Participant].

    Reused by both REST (`HTTPBearer`) and WebSocket first-message authentication.
    Never logs plaintext tokens.
    """
    cleaned_token = raw_token.strip()
    if not cleaned_token:
        raise AppException(
            message="Authentication credentials were not provided.",
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="missing_credentials",
        )

    candidate_hash = hash_credential(cleaned_token)

    try:
        participants = list(
            db.execute(
                select(Participant)
                .options(joinedload(Participant.room))
                .where(Participant.token_hash.is_not(None))
            ).scalars()
        )
    except SQLAlchemyError as exc:
        logger.exception("Database error while verifying participant credentials.")
        raise AppException(
            message="Unable to verify credentials due to a database error.",
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            code="database_unavailable",
        ) from exc

    matched: Participant | None = None
    for participant in participants:
        if participant.token_hash and hmac.compare_digest(
            participant.token_hash,
            candidate_hash,
        ):
            matched = participant

    if matched is None:
        logger.warning("REST authentication failed code=invalid_credentials")
        raise AppException(
            message="Invalid participant credentials.",
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="invalid_credentials",
        )

    if not matched.is_active:
        logger.warning(
            "REST authentication rejected inactive participant=%s",
            matched.id,
        )
        raise AppException(
            message="Participant is inactive and cannot access messaging.",
            status_code=status.HTTP_403_FORBIDDEN,
            code="participant_inactive",
        )

    if matched.room is None or not matched.room.is_active:
        logger.warning(
            "REST authentication rejected inactive room=%s",
            matched.room_id,
        )
        raise AppException(
            message="Conversation room is inactive.",
            status_code=status.HTTP_403_FORBIDDEN,
            code="room_inactive",
        )

    return matched


def get_current_participant(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    db: Session = Depends(get_db),
) -> Participant:
    """Resolve and validate the authenticated participant from Bearer credentials."""
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise AppException(
            message="Authentication credentials were not provided.",
            status_code=status.HTTP_401_UNAUTHORIZED,
            code="missing_credentials",
        )

    return authenticate_participant_token(credentials.credentials, db)
