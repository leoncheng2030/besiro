# Windows Build and Validation

## Build

```powershell
cd app
flutter build windows --release
```

Output:

```text
build\windows\x64\runner\Release\besiro.exe
```

The release directory must be distributed as a whole because the EXE depends on
`flutter_windows.dll` and the `data` directory.

## Installer

Build the per-user x64 installer with Inno Setup 7:

```powershell
$env:WINDOWS_FLUTTER_SDK = 'C:\src\flutter'
powershell -NoProfile -ExecutionPolicy Bypass `
  -File .\app\tool\package_windows_installer.ps1
```

The installer is written to:

```text
app\dist\Besiro-Setup-0.8.0.exe
```

It installs to `%LOCALAPPDATA%\Programs\Besiro`, creates Start Menu and
optional desktop shortcuts, and offers an **开机自动启动** task in the installer
wizard. The task is checked by default, writes the current user's `Besiro`
startup entry with `--minimized`, and is removed again on uninstall when it
points into the installed directory. The build script uses the project-local
Inno Setup under `.tools\inno-setup-*` when available, or `-IsccPath` can point
to `ISCC.exe`. Use `-SkipBuild` to package an already-built release directory.

## Host validation

1. Start `besiro.exe`.
2. Confirm the host is online on the **远程协助** page and has a nine-digit
   device ID plus an eight-character link key.
3. From another client, request a session using that ID and key.
4. Confirm the host receives the authorization dialog and accepts the request.

## Multi-monitor control

The Windows host enumerates every active display and pairs each capture source
with its real virtual-desktop rectangle. The controller lists those displays in
the session toolbar. Selecting one replaces the active video track and updates
mouse injection to the same display, so normalized video coordinates cannot
land on a neighboring monitor.

The DXGI Desktop Duplication probe measures the native capture cadence,
dirty-rectangle count and frame interval without involving the encoder or
network:

```powershell
.\tool\build_dxgi_probe.ps1
.\build\dxgi_capture_probe.exe 6
```

## Automatic public signaling

The application starts the signaling page in the background and enrolls or
authenticates automatically. The server supplies a nine-digit numeric device ID
and an eight-character alphanumeric link key; neither is entered by the user.
If the connection drops, the client retries after three seconds unless the user
chose **下线**.

## Current verification

- Windows Debug and Release builds complete.
- Windows and HarmonyOS devices enroll automatically and discover each other
  through the signaling server.
- A HarmonyOS Mate 60 Pro session displayed the Windows desktop using hardware
  H.264 encoding.
- `flutter analyze` passes and the automated test suite passes.

## Performance baseline

The primary path is WebRTC H.264 with hardware Media Foundation encoding and
texture rendering. A real HarmonyOS-to-Windows session measured 39-45 FPS with
5-13 ms RTT and 0.4-1.6 Mbps on a mostly static desktop. The custom encoder trace
confirms Intel Quick Sync H.264 MFT activation and a continuously increasing
encoded-frame count.

## STUN and TURN

Set these environment variables on both peers before launching:

```powershell
$env:BESIRO_STUN_URLS = "stun:stun.example.com:3478"
$env:BESIRO_TURN_URLS = "turn:turn.example.com:3478?transport=udp,turn:turn.example.com:3478?transport=tcp"
$env:BESIRO_TURN_USERNAME = "besiro-user"
$env:BESIRO_TURN_CREDENTIAL = "replace-with-generated-credential"
```

Deploy coturn or another compatible TURN service on the public-IP server for
media relay when direct ICE connectivity is impossible.

## Remaining production work

- Move desktop capture directly to a shared DXGI/D3D11 texture and forward
  DirtyRects without an intermediate CPU copy.
- Measure glass-to-glass latency with an encoded timestamp overlay.
- Add persistent device identity and signed control-plane sessions.
- Split privileged service lifecycle from the interactive capture agent.
- Sign the EXE and installer.
- Add auto-update, crash reporting and rollback.
