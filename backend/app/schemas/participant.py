"""Pydantic schemas for participant endpoints."""

from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field


class ParticipantResponse(BaseModel):
    """Public participant representation (never exposes secret credentials)."""

    model_config = ConfigDict(from_attributes=True)

    id: str = Field(..., description="Participant UUID.")
    room_id: str = Field(..., description="Room UUID.")
    display_name: str = Field(..., description="Participant display name.")
    created_at: datetime = Field(..., description="UTC creation timestamp.")
    is_active: bool = Field(..., description="Whether the participant is active.")


class ParticipantListResponse(BaseModel):
    """Response listing the two participants in the authorized room."""

    room_id: str = Field(..., description="Authorized room UUID.")
    room_name: str = Field(..., description="Authorized room display name.")
    current_participant_id: str = Field(
        ...,
        description="Authenticated participant UUID making the request.",
    )
    participants: list[ParticipantResponse] = Field(
        ...,
        description="The two participants belonging to the authorized room.",
    )
