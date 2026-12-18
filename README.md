<p align="center">
  <img src="branding/besiro-lockup-1600x520.png" alt="Besiro" width="720">
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/leoncheng2030/besiro" alt="License"></a>
  <img src="https://img.shields.io/badge/Flutter-3.50.1-02569B?logo=flutter&logoColor=white" alt="Flutter 3.50.1">
  <img src="https://img.shields.io/badge/status-early%20development-orange" alt="Early development">
  <img src="https://img.shields.io/badge/platform-Windows%20%7C%20Android%20%7C%20HarmonyOS-1F6FEB" alt="Windows, Android and HarmonyOS">
</p>

<p align="center">
  <strong>English</strong> | <a href="README.zh-CN.md">简体中文</a>
</p>

# Besiro

Besiro is an open-source, self-hosted remote desktop project. It connects a
Windows host to a controller over WebRTC, with a small signaling service used
only for presence, authorization, and SDP/ICE exchange.

> **Project status:** early development. Screen sharing and remote input work end
> to end, but Besiro is not yet a production-ready remote support product.

## Highlights

- Windows desktop capture through DXGI and Media Foundation hardware H.264.
- WebRTC media and a DataChannel for mouse, keyboard, and touch-to-mouse input.
- Direct ICE connectivity with configurable STUN and TURN fallback.
- Self-hosted Python/FastAPI signaling service with account and device pairing.
- Trusted-controller reconnects, same-account auto approval, and local revocation.
- Adaptive bitrate and frame-rate control from receiver telemetry.
- Multi-monitor selection, touch input, and zoom controls for remote sessions.
- Flutter UI shared across Windows, Android, and HarmonyOS controllers.

## Platform support

| Platform | Role | Status |
| --- | --- | --- |
| Windows 10/11 x64 | Host and controller | Implemented; Windows host is the primary validated target |
| Android | Controller | Debug builds supported; release signing is not configured |
| HarmonyOS NEXT ARM64 | Controller | Validated on Huawei Mate 60 Pro |
| macOS, iOS, Linux | Flutter scaffolding | Not implemented or device-tested as host platforms |

## Quick start

Besiro does not provide a shared public signaling service. Each operator
deploys and controls their own server.

The client defaults to `http://127.0.0.1:8000` for local development. When using
a remote deployment, enter your own `http://` or `https://` server address on
the login/register screen before signing in.

1. Deploy the signaling server using [server/README.md](server/README.md).
2. Start Besiro on the computer to be controlled and on the controller device.
3. Enter your signaling server address and register or sign in on both devices.
4. Confirm that both devices appear online.
5. Enter the host's nine-digit device ID and eight-character link key on the
   controller, then request a session.
6. Approve the request on the host. WebRTC negotiates a direct path or a
   configured TURN relay.

Prebuilt binaries are not committed to Git. Build locally from source, or use
GitHub Releases when packages are published in the future.

### Windows

Requirements:

- Windows 10/11 x64
- Visual Studio with the Desktop development with C++ workload
- Official Flutter `3.50.1`

```powershell
$env:WINDOWS_FLUTTER_SDK = 'C:\src\flutter'
Set-Location app
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" pub get
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" run -d windows
```

Build a Windows installer from the repository root:

```powershell
$env:WINDOWS_FLUTTER_SDK = 'C:\src\flutter'
powershell -NoProfile -ExecutionPolicy Bypass `
  -File .\app\tool\package_windows_installer.ps1
```

The installer also requires Inno Setup 6/7. See
[Windows build and validation](docs/WINDOWS.md) for host mode, diagnostics, and
STUN/TURN configuration.

### Android controller

```powershell
Set-Location app
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" build apk --debug
```

The output is `build\app\outputs\flutter-apk\app-debug.apk`. Debug builds use
the Flutter template signing key and are not release artifacts.

### HarmonyOS NEXT controller

HarmonyOS builds use the OHOS Flutter fork configured in
`app\ohos\local.properties` or `OHOS_FLUTTER_SDK`:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File .\app\tool\build_ohos.ps1 -Mode debug -Install
```

Signing, device setup, and compatibility notes are in
[HARMONYOS.md](docs/HARMONYOS.md).

## Self-host the signaling server

The signaling service stores accounts, device registration, presence, and
session authorization metadata. Screen video and input remain on the encrypted
WebRTC path and are not sent through the signaling API.

Local development:

```powershell
Set-Location server
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -e ".[test]"
Copy-Item .env.example .env
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload --env-file .env
```

Update `.env` with your own database settings, registration secret, and optional
TURN credentials before starting the service. Full server and deployment
instructions are in [server/README.md](server/README.md) and
[SERVER-DEPLOYMENT.md](docs/SERVER-DEPLOYMENT.md).

A distributor can preconfigure another default at build time:

```powershell
flutter build windows --release `
  --dart-define=BESIRO_SIGNALING_URL=https://remote.example.com
```

## Architecture

```text
Controller
   |
   | WebSocket: presence, authorization, SDP, ICE
   v
Signaling server
   ^
   |
Windows host  <==== WebRTC H.264 video ====  Controller
              <==== Control DataChannel ===>
```

ICE tries direct P2P connectivity first. STUN discovers public candidates, and
TURN is used only when a direct route is unavailable. See
[ARCHITECTURE.md](docs/ARCHITECTURE.md) and
[MEDIA-ENGINE.md](docs/MEDIA-ENGINE.md).

## Project layout

```text
app/lib/core/       protocol types for media and control input
app/lib/media/      WebRTC host/controller sessions and adaptation
app/lib/platform/   Windows capture, display, and input adapters
app/lib/signaling/  device identity, accounts, and session signaling
app/lib/settings/   persistent settings and compatibility migrations
app/lib/ui/         Flutter product UI and Besiro mark
app/native/         Media Foundation encoder and Win32 input-focus helpers
app/tool/           build, packaging, and hardware diagnostic scripts
branding/           Besiro vector masters and icon previews
docs/               architecture, security, roadmap, and platform notes
server/             FastAPI signaling and presence service
```

Large local dependency checkouts such as `third_party/`, virtual environments,
databases, and build outputs are intentionally excluded from version control.

## Security and current limitations

The default `http://127.0.0.1:8000` address is intended for local development
and uses plain HTTP. For any remote or production deployment:

- terminate HTTPS/WSS with a domain and certificate;
- use unique secrets and restrict database access;
- review [docs/SECURITY.md](docs/SECURITY.md) before exposing the service.

Current limitations include:

- no signed production installers or update channel;
- no clipboard sync, file transfer, or audio streaming;
- no Windows service isolation or secure-desktop/UAC design yet;
- one controller per session;
- Android and HarmonyOS remain beta controller targets;
- macOS, iOS, and Linux host support is not implemented.

## Documentation

- [Development guide](docs/DEVELOPMENT.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Adaptive media engine](docs/MEDIA-ENGINE.md)
- [Windows build and validation](docs/WINDOWS.md)
- [HarmonyOS NEXT build](docs/HARMONYOS.md)
- [Signaling server](server/README.md)
- [Security](docs/SECURITY.md)
- [Roadmap](docs/ROADMAP.md)
- [Logo and brand assets](branding/README.md)

## Contributing

Issues and focused pull requests are welcome. Read
[CONTRIBUTING.md](CONTRIBUTING.md) before submitting a change, especially the
testing, security, and platform-validation requirements.

## License

Besiro is released under the [MIT License](LICENSE).

The project uses Flutter, WebRTC, FastAPI, and other open-source components.
Their respective licenses continue to apply to those dependencies.
