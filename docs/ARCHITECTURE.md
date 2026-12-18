# Besiro Architecture

## Goals

- Flutter code owns product UI, navigation, session state and business logic.
- The same controller works on Windows, Android, macOS, iOS and Linux.
- Host-specific capture and input remain native platform adapters.
- Signaling establishes authenticated sessions and exchanges SDP/ICE metadata.
- WebRTC carries video and the control DataChannel.
- TURN is used only when WebRTC ICE cannot find a direct route.

## Layers

```text
Flutter UI
  connection / device / session / settings
        |
SignalingClient
  device presence / authorization / SDP / ICE
        |
WebRTC peer connection
  DTLS-SRTP video / DataChannel input
        |
Network
  ICE P2P / STUN / TURN fallback
```

Host-side platform adapters:

```text
WebRTC desktop capture -> WMF H.264 MFT
WindowsInputInjector -> SendInput
```

## WebRTC media plane

The signaling WebSocket carries device presence, session authorization, SDP and
ICE candidates. Once a session is accepted, both peers create a WebRTC peer
connection:

```text
Windows desktop source
  -> WebRTC video capture
  -> WMF hardware H.264 MFT
  -> ICE/DTLS-SRTP
  -> controller video decoder
  -> Flutter Texture
```

WebRTC handles inter-frame video compression, congestion control and dynamic
bitrate. Control input and monitor state travel over the WebRTC DataChannel.

STUN and TURN are configurable through `BESIRO_STUN_URLS`, `BESIRO_TURN_URLS`,
`BESIRO_TURN_USERNAME` and `BESIRO_TURN_CREDENTIAL`.
Legacy `RC_*` environment variables remain accepted when the corresponding
`BESIRO_*` variable is not set.

### Control plane

A small signaling API owns device discovery and route coordination:

```text
POST /v1/devices/register
POST /v1/sessions
POST /v1/sessions/{id}/offer
POST /v1/sessions/{id}/answer
POST /v1/sessions/{id}/ice
DELETE /v1/sessions/{id}
```

The signaling service should know device public keys, session IDs and ICE
candidates. It should never receive screen/input plaintext or transport keys.

### Connection policy

```text
1. Try direct LAN/public-IP path.
2. Run ICE/STUN and use a P2P data channel if reachable.
3. Fall back to TURN relay when connectivity checks fail.
4. Keep the encrypted session while migrating paths.
5. Record the selected path in diagnostics without exposing addressed payloads.
```

The UI should show `直连`, `P2P` or `中继` so latency and service cost are visible.

### Relay rules

- Pair exactly two authenticated session participants.
- Accept opaque fixed-size or framed byte chunks.
- Enforce per-session quotas, idle timeouts and backpressure.
- Never terminate the Besiro encryption layer.
- Rotate session credentials and keep control-plane credentials short-lived.

## Product boundaries

These remain separate native capabilities:

- screen capture and protected-content behavior
- mouse/keyboard injection
- secure-desktop and UAC behavior
- audio capture
- USB redirection
- virtual display drivers
- automatic updates and privileged service lifecycle

Keeping these out of Flutter prevents a UI or Dart runtime crash from gaining
kernel-level impact and allows each platform adapter to be replaced independently.
