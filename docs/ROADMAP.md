# Product Roadmap

## M0 - Vertical slice (complete)

- Flutter cross-platform shell
- Automatic signaling device enrollment and authorization
- Windows desktop capture and input injection
- WebRTC H.264 media and hardware MFT encoding
- HarmonyOS NEXT controller on a real Mate 60 Pro

## M1 - Internet product alpha

- Signaling service deployment with TLS
- ICE/STUN direct P2P with TURN fallback
- Visible path indicator and automatic reconnect
- Persistent device identity with controller-approved public-key binding
- Session list, revocation and audit events
- Heartbeats, bandwidth telemetry and structured diagnostics

Exit criteria: connection succeeds across carrier NAT, symmetric NAT and a
deliberately blocked UDP path, with relay traffic containing no plaintext.

## M2 - Besiro Adaptive Media Engine and daily usability

- DXGI Desktop Duplication capture
- Dirty/move rectangle coalescing and a tiled delta fallback
- Media Foundation hardware H.264 decode
- Receiver feedback, adaptive bitrate and frame dropping
- Clipboard synchronization and file transfer channels
- Audio, remote cursor and keyboard-layout handling
- Local confirmation, access whitelist and one-time access mode

Exit criteria: interactive 1080p desktop at stable latency with less than 5% CPU
used by a hardware encoder on supported GPUs.

## M3 - Production host

- Windows service plus user-session agent
- Constrained named-pipe RPC with explicit ACLs
- Session-0 isolation, reconnect after desktop switch and lock-screen strategy
- Code signing, update signing, rollback and crash reporting opt-in
- Installer/uninstaller and firewall rules scoped by profile

Exit criteria: security review, upgrade/rollback test, service abuse tests and
clean uninstall without stale services or drivers.

## M4 - Distribution

- Account/payment or self-host licensing
- Team and device management
- Windows installer, MSIX and mobile release builds
- macOS/Linux host adapters
- Privacy policy, acceptable-use policy and support diagnostics
