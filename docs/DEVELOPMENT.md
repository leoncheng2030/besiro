# Development Guide

## Required toolchains

Besiro deliberately separates the Windows and HarmonyOS Flutter toolchains.

| Component | Toolchain |
| --- | --- |
| Windows app, tests, and analysis | Official Flutter `3.50.1` |
| HarmonyOS NEXT HAP | OHOS Flutter `3.47.4` through `app/tool/build_ohos.ps1` |
| Signaling server | Python `3.11+` |
| Windows native compilation | Visual Studio C++ desktop workload |
| Windows installer | Inno Setup 6 or 7 |

Set `WINDOWS_FLUTTER_SDK` to the official SDK root before using Windows
packaging scripts. Do not resolve Windows dependencies with the OHOS Flutter SDK
or the OHOS WebRTC override.

## Flutter app

```powershell
$env:WINDOWS_FLUTTER_SDK = 'C:\src\flutter'
Set-Location app
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" pub get
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" analyze
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" test
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" run -d windows
```

Build a release executable:

```powershell
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" build windows --release
```

Output:

```text
app\build\windows\x64\runner\Release\besiro.exe
```

### Current validation notes

- `flutter analyze` currently reports two unused-code warnings in
  `lib/platform/windows_text_input_probe.dart`.
- Under Flutter `3.50.1`, the full test suite currently has one known failing
  tooltip assertion in `test/remote_view_test.dart`. Other app and server tests
  are expected to pass.

These are known cleanup items and good first contributions.

## Android debug build

```powershell
$env:WINDOWS_FLUTTER_SDK = 'C:\src\flutter'
Set-Location app
& "$env:WINDOWS_FLUTTER_SDK\bin\flutter.bat" build apk --debug
```

The APK uses the Flutter template debug signing key until a release keystore is
configured.

## HarmonyOS NEXT

The build script reads `OHOS_FLUTTER_SDK` or `app\ohos\local.properties`,
temporarily installs `pubspec_overrides.ohos.yaml`, applies required OHOS
WebRTC compatibility fixes, and restores the official dependency files:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File .\app\tool\build_ohos.ps1 -Mode debug -Install
```

Do not commit `build-profile.json5` from `app\ohos`, signing material, device
IDs, or local SDK paths. See [HARMONYOS.md](HARMONYOS.md).

## Signaling server

```powershell
Set-Location server
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -e ".[test]"
Copy-Item .env.example .env
.\.venv\Scripts\python.exe -m pytest -q
uvicorn app.main:app --host 127.0.0.1 --port 8000 --reload --env-file .env
```

`BESIRO_*` variables are preferred. Legacy `RC_*` names remain accepted for
existing deployments.

The client defaults to `http://127.0.0.1:8000`. For development against another
server, either enter its URL on the login/register screen or provide a build-time
default:

```powershell
flutter run -d windows `
  --dart-define=BESIRO_SIGNALING_URL=https://remote.example.com
```

## Native Windows helpers

Build the adaptive media engine, probe, and native test:

```powershell
.\app\tool\build_media_engine.ps1
```

Build the UI Automation text-focus helper:

```powershell
.\app\tool\build_input_focus.ps1
```

Build the DXGI capture probe:

```powershell
.\app\tool\build_dxgi_probe.ps1
```

The scripts place intermediate object files under `app\build` rather than the
repository root.

## Windows packaging

```powershell
$env:WINDOWS_FLUTTER_SDK = 'C:\src\flutter'
powershell -NoProfile -ExecutionPolicy Bypass `
  -File .\app\tool\package_windows_installer.ps1
```

The installer is written to `app\dist\Besiro-Setup-<version>.exe`.

## Repository hygiene

The following are local-only and ignored by Git:

- third-party source/build caches under `third_party/`;
- Python virtual environments and caches;
- `app\build`, `app\dist`, and generated Flutter files;
- local databases and verification screenshots;
- `.env`, `.codex`, local SDK configuration, and signing material.

Never force-add ignored files without reviewing them for secrets and personal
data.
