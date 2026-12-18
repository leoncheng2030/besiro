# Security Model

## Implemented

- The signaling service generates a persistent nine-digit device ID and
  eight-character link key during enrollment.
- Each device authenticates to the signaling WebSocket with its server-issued
  device token.
- A controller must know the target device ID and link key before the server
  creates a session request, unless the host has explicitly trusted that
  same-account controller.
- The host must explicitly accept an incoming session unless the user enabled
  same-account automatic approval or previously trusted that controller.
- Trusted-controller records are scoped to the host device and can be revoked
  from settings.
- WebRTC uses DTLS-SRTP for media and a DTLS-protected DataChannel for input.
- SDP and ICE are exchanged only after the host accepts the signaling session.
- Stale mouse-move events are coalesced to avoid input lag.
- Held mouse buttons and keyboard keys are released when a controller disconnects.
- TURN relays encrypted WebRTC media and cannot decode screen or input payloads.

## Not yet production-ready

- The cryptographic protocol needs independent review and test vectors before a
  public release.
- The signaling endpoint must be deployed behind TLS before public use.
- Host and controller display names are visible to the signaling service.
- Link keys are long-lived and there is no key-rotation UI yet.
- There is no certificate-backed update channel or signed installer yet.
- The host still runs in the interactive user process rather than a hardened
  LocalSystem service plus a constrained user-session agent.
- Secure Attention Sequence, UAC secure desktop and the Windows lock screen are
  not handled.
- There is no full audit log, screen recording policy or enterprise authorization.

## Public deployment checklist

1. Expose only the signaling service through HTTPS/WSS; do not open an inbound
   remote-control port on Windows hosts.
2. Keep the host and controller clocks reasonably synchronized.
3. Rotate link keys and device tokens when adding production identity controls.
4. Never publish a device ID and link key together in a chat room or ticket.
5. Add persistent device public keys and signed control-plane sessions before
   unattended access.
6. Put the signaling service behind a normal TLS reverse proxy. Signaling TLS is
   separate from the end-to-end remote-session encryption.
7. Rate-limit at both application and edge-firewall layers.
8. Review platform privacy indicators and allow the local user to terminate a
   session immediately.
