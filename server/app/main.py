from __future__ import annotations

import asyncio
import json
import time
from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI, Header, HTTPException, WebSocket
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from .config import Settings
from .database import Database, MySQLDatabase
from .models import (
    BindDeviceRequest,
    EnrollDeviceRequest,
    LoginRequest,
    RegisterDeviceRequest,
    RegisterDeviceResponse,
    RegisterUserRequest,
    TurnCredentialsResponse,
    UserAuthResponse,
    UserProfile,
)
from .security import (
    create_device_token,
    create_device_id,
    create_link_key,
    create_turn_credentials,
    create_user_id,
    create_user_token,
    hash_token,
    hash_password,
    secrets_equal,
    verify_password,
)
from .signaling import ClientConnection, SignalingHub


def create_app(settings: Settings | None = None) -> FastAPI:
    config = settings or Settings.from_env()
    database = (
        MySQLDatabase(
            config.mysql_host,
            config.mysql_port,
            config.mysql_user,
            config.mysql_password,
            config.mysql_database,
        )
        if config.database_backend == "mysql"
        else Database(config.database_path)
    )
    hub = SignalingHub(database)
    bearer = HTTPBearer(auto_error=False)

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        yield
        database.close()

    app = FastAPI(
        title="Besiro Signaling",
        version="0.1.0",
        lifespan=lifespan,
    )

    def authenticate_bearer(
        credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
    ) -> dict:
        if credentials is None or credentials.scheme.lower() != "bearer":
            raise HTTPException(status_code=401, detail="Bearer token required")
        device_id = credentials.credentials.split(".", 1)[0]
        token = credentials.credentials.split(".", 1)[1] if "." in credentials.credentials else ""
        device = database.authenticate_device(device_id, hash_token(token))
        if device is None:
            raise HTTPException(status_code=401, detail="Invalid device token")
        return device

    def authenticate_user_bearer(
        credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
    ) -> dict:
        if credentials is None or credentials.scheme.lower() != "bearer":
            raise HTTPException(status_code=401, detail="User token required")
        user = database.authenticate_user_token(
            hash_token(credentials.credentials)
        )
        if user is None:
            raise HTTPException(status_code=401, detail="Invalid user token")
        return user

    def issue_user_auth(user: dict) -> UserAuthResponse:
        token = create_user_token()
        expires_at = int(time.time()) + config.user_token_ttl_seconds
        database.create_user_token(hash_token(token), user["user_id"], expires_at)
        return UserAuthResponse(
            access_token=token,
            expires_at=expires_at,
            user=UserProfile(
                user_id=user["user_id"],
                username=user["username"],
                display_name=user["display_name"],
            ),
        )

    @app.get("/healthz")
    async def healthz() -> dict:
        return {"status": "ok"}

    @app.post("/v1/users/register", response_model=UserAuthResponse)
    async def register_user(request: RegisterUserRequest) -> UserAuthResponse:
        user_id = create_user_id()
        if not database.create_user(
            user_id,
            request.username,
            request.display_name,
            hash_password(request.password),
        ):
            raise HTTPException(status_code=409, detail="Username already exists")
        user = database.get_user(user_id)
        if user is None:
            raise HTTPException(status_code=500, detail="Unable to load user")
        database.audit("user.registered")
        return issue_user_auth(user)

    @app.post("/v1/users/login", response_model=UserAuthResponse)
    async def login_user(request: LoginRequest) -> UserAuthResponse:
        user = database.get_user_by_username(request.username)
        if user is None or not verify_password(
            request.password,
            user["password_hash"],
        ):
            raise HTTPException(status_code=401, detail="Invalid username or password")
        database.audit("user.login")
        return issue_user_auth(user)

    @app.get("/v1/users/me", response_model=UserProfile)
    async def user_me(user: dict = Depends(authenticate_user_bearer)) -> UserProfile:
        return UserProfile(
            user_id=user["user_id"],
            username=user["username"],
            display_name=user["display_name"],
        )

    @app.post("/v1/devices/register", response_model=RegisterDeviceResponse)
    async def register_device(
        request: RegisterDeviceRequest,
        registration_secret: str = Header(
            default="",
            alias="X-Registration-Secret",
        ),
    ) -> RegisterDeviceResponse:
        if not secrets_equal(registration_secret, config.registration_secret):
            raise HTTPException(status_code=403, detail="Registration denied")
        token = create_device_token()
        link_key = create_link_key()
        database.upsert_device(
            request.device_id,
            request.display_name,
            request.public_key,
            hash_token(token),
            hash_token(link_key),
        )
        database.audit("device.registered", device_id=request.device_id)
        return RegisterDeviceResponse(
            device_id=request.device_id,
            display_name=request.display_name,
            token=f"{request.device_id}.{token}",
            link_key=link_key,
        )

    @app.post("/v1/devices/enroll", response_model=RegisterDeviceResponse)
    async def enroll_device(
        request: EnrollDeviceRequest,
        user: dict = Depends(authenticate_user_bearer),
    ) -> RegisterDeviceResponse:
        for attempt in range(10):
            device_id = create_device_id()
            token = create_device_token()
            link_key = create_link_key()
            try:
                database.upsert_device(
                    device_id,
                    request.display_name,
                    request.public_key,
                    hash_token(token),
                    hash_token(link_key),
                    user["user_id"],
                )
                break
            except Exception:
                if attempt == 9:
                    raise
        database.audit("device.enrolled", device_id=device_id)
        return RegisterDeviceResponse(
            device_id=device_id,
            display_name=request.display_name,
            token=f"{device_id}.{token}",
            link_key=link_key,
        )

    @app.post("/v1/devices/bind")
    async def bind_device(
        request: BindDeviceRequest,
        user: dict = Depends(authenticate_user_bearer),
    ) -> dict:
        raw_token = request.device_token
        if "." in raw_token:
            token_device_id, raw_token = raw_token.split(".", 1)
            if token_device_id != request.device_id:
                raise HTTPException(status_code=401, detail="Device token mismatch")
        result = database.bind_device(
            request.device_id,
            hash_token(raw_token),
            user["user_id"],
        )
        if result == "invalid":
            raise HTTPException(status_code=401, detail="Invalid device token")
        if result == "conflict":
            raise HTTPException(status_code=409, detail="Device belongs to another user")
        return {
            "bound": True,
            "device_id": request.device_id,
            "user_id": user["user_id"],
        }

    @app.get("/v1/devices/me")
    async def device_me(device: dict = Depends(authenticate_bearer)) -> dict:
        return {
            "device_id": device["device_id"],
            "display_name": device["display_name"],
            "public_key": device["public_key"],
        }

    @app.get("/v1/turn-credentials", response_model=TurnCredentialsResponse)
    async def turn_credentials(
        device: dict = Depends(authenticate_bearer),
    ) -> TurnCredentialsResponse:
        if not config.turn_secret or not config.turn_urls:
            raise HTTPException(status_code=503, detail="TURN is not configured")
        username, credential, expires_at = create_turn_credentials(
            config.turn_secret,
            device["device_id"],
            config.turn_ttl_seconds,
        )
        return TurnCredentialsResponse(
            username=username,
            credential=credential,
            urls=list(config.turn_urls),
            expires_at=expires_at,
        )

    @app.websocket("/v1/ws")
    async def websocket_endpoint(websocket: WebSocket) -> None:
        await websocket.accept()
        remote_address = (
            f"{websocket.client.host}:{websocket.client.port}"
            if websocket.client
            else None
        )
        connection: ClientConnection | None = None
        try:
            raw = await asyncio.wait_for(
                websocket.receive_text(),
                timeout=config.auth_timeout_seconds,
            )
            if len(raw.encode("utf-8")) > config.max_message_bytes:
                await websocket.close(code=1009)
                return
            message = json.loads(raw)
            if message.get("type") != "auth":
                await websocket.close(code=4000, reason="Authentication required")
                return
            payload = message.get("payload", {})
            device_id = str(payload.get("device_id", ""))
            supplied_token = str(payload.get("token", ""))
            if "." in supplied_token:
                token_device_id, raw_token = supplied_token.split(".", 1)
                if token_device_id != device_id:
                    await websocket.close(code=4003, reason="Device token mismatch")
                    return
                supplied_token = raw_token
            device = database.authenticate_device(
                device_id,
                hash_token(supplied_token),
            )
            if device is None:
                database.audit(
                    "auth.failed",
                    device_id=device_id,
                    remote_address=remote_address,
                )
                await websocket.close(code=4003, reason="Invalid device token")
                return
            owner = (
                database.get_user(device["owner_user_id"])
                if device.get("owner_user_id")
                else None
            )
            if owner is None:
                await websocket.close(
                    code=4003,
                    reason="Device is not bound to a user",
                )
                return
            connection = ClientConnection(
                device_id=device_id,
                user_id=owner["user_id"],
                display_name=device["display_name"],
                websocket=websocket,
            )
            await hub.connect(connection)
            database.audit(
                "device.online",
                device_id=device_id,
                remote_address=remote_address,
            )
            await connection.send(
                {
                    "type": "auth.ok",
                    "payload": {
                        "device_id": device_id,
                        "display_name": device["display_name"],
                        "user": {
                            "user_id": owner["user_id"],
                            "username": owner["username"],
                            "display_name": owner["display_name"],
                        },
                    },
                }
            )

            while True:
                raw = await websocket.receive_text()
                if len(raw.encode("utf-8")) > config.max_message_bytes:
                    await websocket.close(code=1009)
                    break
                message = json.loads(raw)
                message_type = message.get("type")
                payload = message.get("payload", {})
                if not isinstance(payload, dict):
                    await connection.send(
                        {
                            "type": "error",
                            "payload": {
                                "code": "invalid_request",
                                "message": "payload must be an object",
                            },
                        }
                    )
                    continue
                if message_type == "session.request":
                    await hub.request_session(connection, payload)
                elif message_type == "presence.list":
                    await hub.list_presence(connection)
                elif message_type == "trusted_devices.sync":
                    await hub.sync_trusted_controllers(connection, payload)
                elif message_type == "session.accept":
                    await hub.accept_session(connection, payload)
                elif message_type == "session.reject":
                    await hub.reject_session(connection, payload)
                elif message_type == "session.signal":
                    await hub.relay_signal(connection, payload)
                elif message_type == "session.close":
                    await hub.close_session(connection, payload)
                elif message_type == "ping":
                    await connection.send(
                        {"type": "pong", "payload": payload}
                    )
                else:
                    await connection.send(
                        {
                            "type": "error",
                            "payload": {
                                "code": "unknown_message",
                                "message": f"Unknown message type: {message_type}",
                            },
                        }
                    )
        except TimeoutError:
            await websocket.close(code=4008, reason="Authentication timed out")
        except json.JSONDecodeError:
            await websocket.close(code=4002, reason="Invalid JSON")
        except Exception:
            if connection is not None:
                database.audit(
                    "connection.error",
                    device_id=connection.device_id,
                    remote_address=remote_address,
                )
        finally:
            if connection is not None:
                await hub.disconnect(connection)
                database.audit(
                    "device.offline",
                    device_id=connection.device_id,
                    remote_address=remote_address,
                )

    return app


app = create_app()
