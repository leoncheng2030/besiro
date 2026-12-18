# Besiro Signaling Server

Python/FastAPI service for device registration, presence and WebRTC signaling.
Media remains peer-to-peer. TURN is optional and only used when ICE cannot find a
direct route.

## Local run

```powershell
cd server
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -e ".[test]"
Copy-Item .env.example .env
# Edit .env with the MySQL connection and a long registration secret.
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload --env-file .env
```

Health check:

```powershell
Invoke-RestMethod http://127.0.0.1:8000/healthz
```

## Device registration

Users register or sign in once. The desktop and HarmonyOS clients then enroll
automatically with the user's Bearer token. The server generates a nine-digit
numeric device ID, an eight-character alphanumeric link key, and a device token.
Users do not configure the signaling URL or enter enrollment credentials.

```text
POST /v1/devices/enroll
Authorization: Bearer <user-access-token>
{
  "display_name": "My computer",
  "public_key": "base64-ed25519-public-key"
}
```

Existing administrator-controlled registration remains available through
`/v1/devices/register`.

```powershell
$body = @{
  device_id = "device-demo-001"
  display_name = "Demo PC"
  public_key = "base64-ed25519-public-key"
} | ConvertTo-Json

Invoke-RestMethod `
  -Method Post `
  -Uri http://127.0.0.1:8000/v1/devices/register `
  -Headers @{ "X-Registration-Secret" = $env:BESIRO_REGISTRATION_SECRET } `
  -ContentType "application/json" `
  -body $body
```

The returned token is shown once and is used as the first WebSocket message:

```json
{
  "type": "auth",
  "payload": {
    "device_id": "device-demo-001",
    "token": "devicesecret"
  }
}
```

## Signaling messages

```text
session.request  controller -> server -> host invitation
session.accept   host -> server -> both peers
session.reject   host -> server -> controller
session.signal   offer/answer/ICE between two accepted peers
session.close
ping / pong
```

Signal example:

```json
{
  "type": "session.signal",
  "payload": {
    "session_id": "session-id",
    "signal_type": "offer",
    "payload": {
      "sdp": "v=0...",
      "type": "offer"
    }
  }
}
```

## Production deployment

1. Create `api.example.com` DNS record.
2. Copy `.env.example` to `.env` and change every secret.
3. Run `docker compose up -d --build`.
4. Open firewall ports 80 and 443.
5. Verify HTTPS and `/healthz`.
6. Back up the MySQL `besiro_controller` database.

TURN remains optional. If enabled, deploy coturn separately:

```bash
docker compose -f deploy/coturn/docker-compose.turn.yml up -d
```

Set the same `BESIRO_TURN_SECRET` in the API and coturn. Add the public TURN URLs to
`BESIRO_TURN_URLS`. The API will issue short-lived HMAC credentials.
Existing deployments may keep the legacy `RC_*` variable names; the server
prefers `BESIRO_*` when both are present.

## Security notes

- Device enrollment requires a valid user Bearer token.
- Presence is scoped to devices owned by the authenticated user.
- Legacy administrator registration remains protected by
  `X-registration-Secret`.
- User passwords use scrypt; user, device and link tokens are stored hashed in
  MySQL.
- Signaling metadata is persisted, but screen, input and TURN credentials are
  never logged.
- Put the API behind Caddy TLS and never expose MySQL or the API's port 8000.
- Rate limiting at the reverse proxy remains required before public launch.
