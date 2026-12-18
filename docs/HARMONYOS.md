# HarmonyOS NEXT build and device test

## Toolchains

This repository uses two SDKs:

- official Flutter `3.50.1` for Windows and host tests;
- OHOS Flutter `3.47.7-ohos-1.0.1` for HAP builds.

The OHOS SDK is read from `app/ohos/local.properties`. The default
`app/pubspec.yaml` uses the official `flutter_webrtc` package. The build script
temporarily applies `app/pubspec_overrides.ohos.yaml` so the OHOS fork receives
its compatible WebRTC implementation. It also applies a narrow compatibility
patch to the OHOS plugin cache because the pinned beta drops collected RTC
statistics before returning them to Dart.

## Build and install

```powershell
cd <repository-root>
powershell -NoProfile -ExecutionPolicy Bypass `
  -File .\app\tool\build_ohos.ps1 -Mode debug -Install
```

Target a specific connected device:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File .\app\tool\build_ohos.ps1 -Mode debug -Install `
  -DeviceId YOUR_DEVICE_ID
```

The signed HAP is generated at:

```text
app\build\ohos\hap\entry-default-signed.hap
```

## Signing

Create a DevEco automatic signing configuration for
`com.besiro.remote`, select the Huawei developer team, and include the target
phone UDID. `hdc install` accepts a debug Profile only. Keep the generated
`app/ohos/build-profile.json5` local because it contains machine-specific
encrypted signing passwords.

For wider distribution, issue a release or designated-device Profile in App
Gallery Connect. Do not reuse debug signing material for production. The
current debug HAP is bound to the test phone and is not suitable for public
distribution.

## Runtime storage

The application uses `path_provider` and a JSON file in its private application
support directory. This avoids the `shared_preferences` plugin being unavailable
on OHOS and keeps the same settings implementation on Windows.

## Current test status

Validated on HUAWEI Mate 60 Pro (API 26) with Windows as
the controlled host:

- signed debug HAP installation and launch;
- Flutter first frame;
- all primary navigation pages;
- settings selection retained after force-stop and relaunch;
- public device registration, presence and session approval;
- automatic signaling login and device enrollment without user configuration;
- server-issued nine-digit device IDs and eight-character link keys;
- direct H.264 video and DataChannel control;
- reliable primary-button down/up delivery over the control channel;
- multi-monitor selection from the session toolbar, with media and pointer
  coordinates switched together;
- manual portrait/landscape rotation from the session toolbar;
- pointer coordinates mapped into the selected monitor rectangle instead of
  leaking into a neighboring display;
- live H.264, FPS, RTT and bitrate telemetry.

On the current 2560x1440 desktop, static content measured about 21-28 FPS with
12-26 ms WebRTC RTT. The full-screen moving test pattern measured about
12-18 FPS at 1.8-3.4 Mbps. The requested target of 20-30 FPS for continuous
motion is not yet met. This is an encoder-path limitation rather than packet
loss; moving to the native Media Foundation hardware encoder is the next
performance milestone. WebRTC RTT is not a glass-to-glass latency measurement.

For public server sessions, both Windows and HarmonyOS need the server URL,
device name, and current registration secret. After that, verify presence,
request/accept, H.264 video, touch coordinates, mouse clicks, wheel and
reconnection.
