"""In-memory single-instance WebSocket connection and presence manager."""

import asyncio
from collections import defaultdict
import logging
from typing import Any

from fastapi import WebSocket

logger = logging.getLogger(__name__)


class ConnectionManager:
    """Tracks authenticated WebSocket connections per room and participant.

    Single-instance limitation: presence and room broadcasts are stored in this
    process's memory. Deploy with exactly one Uvicorn worker (`--workers 1`).
    """

    def __init__(self, *, max_connections_per_participant: int = 10) -> None:
        self._lock = asyncio.Lock()
        self._max_connections_per_participant = max_connections_per_participant
        # room_id -> participant_id -> active WebSocket connections
        self._rooms: dict[str, dict[str, set[WebSocket]]] = defaultdict(
            lambda: defaultdict(set)
        )

    async def connect(
        self,
        websocket: WebSocket,
        *,
        room_id: str,
        participant_id: str,
    ) -> tuple[bool, bool, list[str]]:
        """Register an authenticated WebSocket connection if within connection bounds.

        Returns `(accepted, became_online, online_participant_ids)`.
        """
        async with self._lock:
            participant_sockets = self._rooms[room_id][participant_id]
            if len(participant_sockets) >= self._max_connections_per_participant:
                return False, False, self._online_ids_unlocked(room_id)

            became_online = len(participant_sockets) == 0
            participant_sockets.add(websocket)
            online_ids = self._online_ids_unlocked(room_id)
            logger.info(
                "WebSocket connected room=%s participant=%s active_sockets=%d",
                room_id,
                participant_id,
                len(participant_sockets),
            )
            return True, became_online, online_ids

    async def disconnect(
        self,
        websocket: WebSocket,
        *,
        room_id: str,
        participant_id: str,
    ) -> tuple[bool, list[str]]:
        """Remove a WebSocket connection and clean up empty participant/room buckets.

        Returns `(became_offline, online_participant_ids)`.
        """
        async with self._lock:
            room_participants = self._rooms.get(room_id)
            if not room_participants:
                return False, []

            participant_sockets = room_participants.get(participant_id)
            if not participant_sockets:
                return False, self._online_ids_unlocked(room_id)

            participant_sockets.discard(websocket)
            remaining = len(participant_sockets)
            became_offline = remaining == 0
            if became_offline:
                room_participants.pop(participant_id, None)

            logger.info(
                "WebSocket disconnected room=%s participant=%s remaining_sockets=%d",
                room_id,
                participant_id,
                remaining,
            )

            if not room_participants:
                self._rooms.pop(room_id, None)
                return became_offline, []

            return became_offline, self._online_ids_unlocked(room_id)

    async def get_online_participant_ids(self, room_id: str) -> list[str]:
        """Return participant IDs with at least one active connection in [room_id]."""
        async with self._lock:
            return self._online_ids_unlocked(room_id)

    def _online_ids_unlocked(self, room_id: str) -> list[str]:
        room_participants = self._rooms.get(room_id, {})
        return [
            pid for pid, sockets in room_participants.items() if len(sockets) > 0
        ]

    async def send_json(self, websocket: WebSocket, event: dict[str, Any]) -> bool:
        """Send JSON event to a single WebSocket, returning False if disconnected."""
        try:
            await websocket.send_json(event)
            return True
        except Exception:
            return False

    async def broadcast_to_room(
        self,
        room_id: str,
        event: dict[str, Any],
        *,
        exclude_websocket: WebSocket | None = None,
    ) -> None:
        """Broadcast an event exclusively to authenticated sockets in [room_id]."""
        async with self._lock:
            room_participants = self._rooms.get(room_id, {})
            targets: list[tuple[str, WebSocket]] = [
                (pid, ws)
                for pid, sockets in room_participants.items()
                for ws in sockets
                if ws is not exclude_websocket
            ]

        dead_targets: list[tuple[str, WebSocket]] = []
        for pid, ws in targets:
            ok = await self.send_json(ws, event)
            if not ok:
                dead_targets.append((pid, ws))

        # Clean up any broken sockets discovered during broadcast
        for pid, dead_ws in dead_targets:
            became_offline, online_ids = await self.disconnect(
                dead_ws,
                room_id=room_id,
                participant_id=pid,
            )
            if became_offline:
                logger.info(
                    "Cleaned up stale WebSocket room=%s participant=%s",
                    room_id,
                    pid,
                )
                await self.broadcast_to_room(
                    room_id,
                    {
                        "type": "presence_update",
                        "payload": {
                            "room_id": room_id,
                            "participant_id": pid,
                            "is_online": False,
                            "online_participant_ids": online_ids,
                        },
                    },
                )
