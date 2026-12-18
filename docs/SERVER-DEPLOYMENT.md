# Signaling Server Deployment

Besiro does not publish or operate a shared signaling server for public use.
Each operator deploys their own service and controls its accounts, database,
secrets, certificate, and availability.

## Reference topology

```text
Server:     signaling.example.com
Health:     https://signaling.example.com/healthz
API base:   https://signaling.example.com/v1
WebSocket:  wss://signaling.example.com/v1/ws
Database:   MySQL on a private network
Reverse proxy: Caddy, Nginx, or another TLS terminator
```

Replace `signaling.example.com` with your own domain. Do not publish database
ports or the application's internal port directly.

## Required configuration

Create `server/.env` from `server/.env.example` and set unique values for:

```text
BESIRO_REGISTRATION_SECRET
BESIRO_MYSQL_HOST
BESIRO_MYSQL_PORT
BESIRO_MYSQL_USER
BESIRO_MYSQL_PASSWORD
BESIRO_MYSQL_DATABASE
```

For TURN:

```text
BESIRO_TURN_SECRET
BESIRO_TURN_URLS
BESIRO_TURN_TTL_SECONDS
```

Legacy `RC_*` names remain accepted when the corresponding `BESIRO_*` variable
is not set.

## Deployment checklist

1. Create DNS for your signaling hostname.
2. Provision MySQL and restrict network access to the signaling host.
3. Copy `.env.example` to `.env` and replace every placeholder secret.
4. Start the service with Docker Compose or your process manager.
5. Put the API behind a TLS reverse proxy and expose HTTPS/WSS only.
6. Restrict the database port and application port with firewall rules.
7. Verify `/healthz` through HTTPS.
8. Back up the MySQL database and monitor certificate expiry.

See [server/README.md](../server/README.md) for local development, Docker, Caddy,
coturn, and the signaling protocol.

## Client configuration

The client defaults to `http://127.0.0.1:8000` for local development.

For a remote deployment, enter your own server address on the login/register
screen before signing in:

```text
https://signaling.example.com
```

The client normalizes the address to the `/v1` API and `/v1/ws` WebSocket
endpoints. Distributors can preconfigure a default at build time:

```powershell
flutter build windows --release `
  --dart-define=BESIRO_SIGNALING_URL=https://signaling.example.com
```

## Verification

Automated server tests:

```powershell
Set-Location server
.\.venv\Scripts\python.exe -m pytest -q
```

Two enrolled devices can verify presence, invitation, acceptance, and signal
forwarding with:

```powershell
python tools/remote_smoke_test.py `
  wss://signaling.example.com/v1/ws `
  CONTROLLER_ID CONTROLLER_TOKEN HOST_ID HOST_TOKEN
```

A successful run prints:

```text
REMOTE_SIGNALING_OK
```

## Security requirements

- Use HTTPS/WSS for every remote deployment.
- Never expose the signaling service, database, or TURN management API over
  plain HTTP.
- Use long random secrets and rotate them if a deployment is shared or exposed.
- Enable rate limiting and request-size limits at the reverse proxy.
- Persist only the metadata required for accounts, enrollment, and signaling.
- Review [SECURITY.md](SECURITY.md) before accepting untrusted users.
