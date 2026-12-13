"""Idempotent database seeding and safe credential rotation for the room."""

import logging

from sqlalchemy import select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.core.config import Settings
from app.core.security import hash_credential
from app.models import Participant, Room

logger = logging.getLogger(__name__)


def ensure_initial_room_and_participants(
    db: Session,
    settings: Settings,
) -> Room:
    """Ensure one initial room and two participants exist; rotate token hashes safely."""
    token_1, token_2 = settings.validate_participant_tokens()
    tokens = [token_1, token_2]
    names = [settings.participant_1_name, settings.participant_2_name]

    try:
        room = db.execute(
            select(Room).order_by(Room.created_at.asc()).limit(1)
        ).scalar_one_or_none()

        created_room = False
        if room is None:
            room = Room(
                name=settings.initial_room_name,
                is_active=True,
            )
            db.add(room)
            db.flush()
            created_room = True

        existing_participants = list(
            db.execute(
                select(Participant)
                .where(Participant.room_id == room.id)
                .order_by(Participant.created_at.asc())
            ).scalars()
        )

        # Two-pass rotation avoids UNIQUE constraint collisions when swapping or rotating tokens.
        pending_updates: list[tuple[int, Participant, str]] = []
        for index, participant in enumerate(existing_participants[:2]):
            configured_token = tokens[index]
            if configured_token is not None:
                expected_hash = hash_credential(configured_token)
                if participant.token_hash != expected_hash:
                    pending_updates.append((index, participant, expected_hash))

        if pending_updates:
            for _, participant, _ in pending_updates:
                participant.token_hash = None
            db.flush()

            for index, participant, expected_hash in pending_updates:
                participant.token_hash = expected_hash
                logger.info(
                    "Rotated credential hash for participant slot %d (%s).",
                    index + 1,
                    participant.id,
                )

        # Provision missing participant slots up to the fixed limit of 2
        created_participants = 0
        for index in range(len(existing_participants), 2):
            configured_token = tokens[index]
            db.add(
                Participant(
                    room_id=room.id,
                    display_name=names[index],
                    token_hash=(
                        hash_credential(configured_token)
                        if configured_token is not None
                        else None
                    ),
                    is_active=True,
                )
            )
            created_participants += 1

        db.commit()
        db.refresh(room)

        if created_room or created_participants:
            logger.info(
                "Database seeded room=%s (created_room=%s, created_participants=%d).",
                room.id,
                created_room,
                created_participants,
            )
        return room
    except SQLAlchemyError:
        db.rollback()
        logger.exception("Failed during initial room/participant seeding.")
        raise
