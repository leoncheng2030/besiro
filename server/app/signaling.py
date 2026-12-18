from __future__ import annotations

import asyncio
import json
import uuid
from dataclasses import dataclass, field

from fastapi import WebSocket

from .database import Database
from .security import hash_token


@dataclass(slots=True)
class ClientConnection:
    device_id: str
    user_id: str
    display_name: str
    websocket: WebSocket
    trusted_controller_ids: set[str] = field(default_factory=set)
    send_lock: asyncio.Lock = field(default_factory=asyncio.Lock)

    async def send(self, message: dict) -> None:
        async with self.send_lock:
            await self.websocket.send_text(
                json.dumps(message, separators=(",", ":"))
            )


@dataclass(slots=True)
class LiveSession:
    session_id: str
    host_id: str
    controller_id: str
    state: str = "ringing"


class SignalingHub:
    def __init__(self, database: Database) -> None:
        self.database = database
        self._connections: dict[str, ClientConnection] = {}
        self._sessions: dict[str, LiveSession] = {}
        self._lock = asyncio.Lock()

    async def connect(self, connection: ClientConnection) -> None:
        old: ClientConnection | None
        async with self._lock:
            old = self._connections.get(connection.device_id)
            self._connections[connection.device_id] = connection
        if old is not None and old is not connection:
            try:
                await old.send(
                    {
                        "type": "session_replaced",
                        "payload": {"message": "A newer connection replaced this device."},
                    }
                )
                await old.websocket.close(code=4001)
            except Exception:
                pass

    async def disconnect(self, connection: ClientConnection) -> None:
        async with self._lock:
            if self._connections.get(connection.device_id) is connection:
                self._connections.pop(connection.device_id, None)

    async def request_session(
        self,
        connection: ClientConnection,
        payload: dict,
    ) -> None:
        target_id = str(payload.get("target_device_id", ""))
        if not target_id:
            await self._error(connection, "invalid_request", "target_device_id is required")
            return
        if target_id == connection.device_id:
            await self._error(connection, "invalid_request", "Cannot connect to self")
            return
        link_key = str(payload.get("link_key", ""))
        async with self._lock:
            target = self._connections.get(target_id)
            if target is None:
                await self._error(connection, "device_offline", "Target device is offline")
                return
            same_account = target.user_id == connection.user_id
            trusted = (
                same_account
                and connection.device_id in target.trusted_controller_ids
            )
            if not trusted and not self.database.authenticate_link_key(
                target_id,
                hash_token(link_key),
            ):
                await self._error(
                    connection,
                    "invalid_link_key",
                    "Invalid link key",
                )
                return
            session_id = uuid.uuid4().hex
            session = LiveSession(
                session_id=session_id,
                host_id=target_id,
                controller_id=connection.device_id,
            )
            self._sessions[session_id] = session

        self.database.create_session(
            session_id,
            host_id=target_id,
            controller_id=connection.device_id,
        )
        await target.send(
            {
                "type": "session.invite",
                "payload": {
                    "session_id": session_id,
                    "controller_device_id": connection.device_id,
                    "controller_display_name": connection.display_name,
                    "same_account": same_account,
                    "trusted": trusted,
                },
            }
        )
        await connection.send(
            {
                "type": "session.ringing",
                "payload": {
                    "session_id": session_id,
                    "host_device_id": target_id,
                },
            }
        )

    async def list_presence(self, connection: ClientConnection) -> None:
        visible_ids = self.database.online_device_ids_for_user(connection.user_id)
        async with self._lock:
            devices = [
                {
                    "device_id": client.device_id,
                    "display_name": client.display_name,
                    "trusted": (
                        connection.device_id in client.trusted_controller_ids
                    ),
                }
                for client in self._connections.values()
                if client.device_id != connection.device_id
                and client.device_id in visible_ids
            ]
        await connection.send(
            {
                "type": "presence.list",
                "payload": {"devices": devices},
            }
        )

    async def sync_trusted_controllers(
        self,
        connection: ClientConnection,
        payload: dict,
    ) -> None:
        raw_ids = payload.get("device_ids")
        if not isinstance(raw_ids, list) or len(raw_ids) > 100:
            await self._error(
                connection,
                "invalid_request",
                "device_ids must be a list with at most 100 entries",
            )
            return

        trusted_ids: set[str] = set()
        for raw_id in raw_ids:
            node_id = str(raw_id)
            if not node_id or node_id == connection.device_id:
                continue
            device = self.database.get_device(node_id)
            if device is None or device.get("owner_user_id") != connection.user_id:
                continue
            trusted_ids.add(node_id)

        connection.trusted_controller_ids = trusted_ids
        self.database.audit(
            "trusted_devices.updated",
            device_id=connection.device_id,
        )

        async with self._lock:
            peers = [
                client
                for client in self._connections.values()
                if client.user_id == connection.user_id
            ]
        for peer in peers:
            await self.list_presence(peer)

    async def accept_session(
        self,
        connection: ClientConnection,
        payload: dict,
    ) -> None:
        session = await self._authorized_session(connection, payload, host_only=True)
        if session is None:
            return
        async with self._lock:
            if session.state != "ringing":
                await self._error(connection, "invalid_state", "Session is no longer ringing")
                return
            session.state = "accepted"
        self.database.update_session(session.session_id, "accepted")
        auto_approved = payload.get("auto_approved") is True
        self.database.audit(
            "session.accepted",
            device_id=connection.device_id,
            session_id=session.session_id,
        )
        if auto_approved:
            self.database.audit(
                "session.auto_accepted",
                device_id=connection.device_id,
                session_id=session.session_id,
            )
        message = {
            "type": "session.accepted",
            "payload": {"session_id": session.session_id},
        }
        await self._send_device(session.host_id, message)
        await self._send_device(session.controller_id, message)

    async def reject_session(
        self,
        connection: ClientConnection,
        payload: dict,
    ) -> None:
        session = await self._authorized_session(connection, payload, host_only=True)
        if session is None:
            return
        async with self._lock:
            session.state = "rejected"
            self._sessions.pop(session.session_id, None)
        self.database.update_session(session.session_id, "rejected")
        await self._send_device(
            session.controller_id,
            {
                "type": "session.rejected",
                "payload": {"session_id": session.session_id},
            },
        )

    async def relay_signal(
        self,
        connection: ClientConnection,
        payload: dict,
    ) -> None:
        session = await self._authorized_session(connection, payload)
        if session is None:
            return
        if session.state != "accepted":
            await self._error(connection, "invalid_state", "Session is not accepted")
            return
        signal_type = payload.get("signal_type")
        signal_payload = payload.get("payload")
        if not isinstance(signal_type, str) or not isinstance(signal_payload, dict):
            await self._error(connection, "invalid_request", "Invalid signal payload")
            return
        target_id = (
            session.host_id
            if connection.device_id == session.controller_id
            else session.controller_id
        )
        await self._send_device(
            target_id,
            {
                "type": "session.signal",
                "payload": {
                    "session_id": session.session_id,
                    "from_device_id": connection.device_id,
                    "signal_type": signal_type,
                    "payload": signal_payload,
                },
            },
        )

    async def close_session(
        self,
        connection: ClientConnection,
        payload: dict,
    ) -> None:
        session = await self._authorized_session(connection, payload)
        if session is None:
            return
        async with self._lock:
            session.state = "closed"
            self._sessions.pop(session.session_id, None)
        self.database.update_session(session.session_id, "closed")
        target_id = (
            session.host_id
            if connection.device_id == session.controller_id
            else session.controller_id
        )
        await self._send_device(
            target_id,
            {
                "type": "session.closed",
                "payload": {"session_id": session.session_id},
            },
        )

    async def _authorized_session(
        self,
        connection: ClientConnection,
        payload: dict,
        *,
        host_only: bool = False,
    ) -> LiveSession | None:
        session_id = str(payload.get("session_id", ""))
        async with self._lock:
            session = self._sessions.get(session_id)
        if session is None:
            await self._error(connection, "session_not_found", "Session not found")
            return None
        allowed = {session.host_id, session.controller_id}
        if connection.device_id not in allowed:
            await self._error(connection, "forbidden", "Device is not in this session")
            return None
        if host_only and connection.device_id != session.host_id:
            await self._error(connection, "forbidden", "Only the host may perform this action")
            return None
        return session

    async def _send_device(self, device_id: str, message: dict) -> None:
        async with self._lock:
            connection = self._connections.get(device_id)
        if connection is not None:
            await connection.send(message)

    async def _error(
        self,
        connection: ClientConnection,
        code: str,
        message: str,
    ) -> None:
        await connection.send(
            {
                "type": "error",
                "payload": {"code": code, "message": message},
            }
        )
