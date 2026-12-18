# Windows WMF H.264 WebRTC SDK audit

Date: 2026-12-03

## Scope

This audit covers the Windows custom `VideoEncoderFactory` that routes H.264
encoding to a hardware Media Foundation MFT after the WebRTC m150 SDK rebuild.

## Build

- WebRTC source target: `libwebrtc`
- Toolchain: Chromium `clang-cl` 23, MSVC linker, x64 Release
- GN generation: 1,539 targets from 256 build files
- Ninja result: success
- Output: `libwebrtc.dll` (13,724,160 bytes)
- FFmpeg is linked statically; the resulting DLL has no `ffmpeg.dll`
  dependency.

## Audit 1: Media and lifecycle

Passed after fixes:

- All Media Foundation calls execute on one dedicated MTA COM media thread.
- MFT activation and `MFStartup`/`MFShutdown` ownership are balanced.
- Async hardware MFT events use a bounded wait instead of an indefinite block.
- Input frames are checked for exact dimensions and a valid I420 conversion.
- Output samples preserve input RTP/NTP timestamps and report H.264
  packetization metadata.
- IDR detection covers Annex-B and length-prefixed AVCC output.
- Keyframe requests use `CODECAPI_AVEncVideoForceKeyFrame`.
- Rate updates change both mean and maximum bitrate.
- Shutdown clears the callback before joining the media thread.

## Audit 2: WebRTC integration

Passed after fixes:

- The factory branch uses `WEBRTC_USE_H264`, matching the generated SDK compile
  definition.
- H.264 is injected before the built-in encoder factory and falls back to the
  built-in factory when no hardware MFT is available.
- Hardware-only enumeration prevents a software MFT from being reported as
  power-efficient.
- `libwebrtc.dll` exports 51 symbols, identical to the previous SDK.
- `flutter_webrtc_plugin.dll` imports only the stable existing wrapper ABI.
- The rebuilt Windows Release application started successfully with the new
  DLL loaded.
- Host-side codec preference already selects H.264 before creating the offer.

## Host hardware probe

The NV12 hardware MFT probe found:

- NVIDIA H.264 Encoder MFT
- Intel Quick Sync Video H.264 Encoder MFT

## Verified hardware path

A real HarmonyOS-to-Windows signaling session produced continuous H.264 frames
through the custom encoder:

- Hardware-only MFT enumeration.
- Intel Quick Sync Video H.264 MFT, vendor `VEN_8086`, successfully activated.
- Asynchronous MFT bound to the Intel UHD Graphics 770 D3D11 device.
- DXGI NV12 input and encoded-frame callback counters advancing for the entire
  live session.

Evidence is stored in
`docs/evidence/wmf-h264-device-session-20261203.log`.

## Remaining media optimization

The WebRTC encoder receives CPU-readable WebRTC frames, converts I420 to NV12,
and uploads the result to a D3D11 NV12 texture before the hardware MFT. Direct
DXGI capture-to-encoder texture sharing and DirtyRects forwarding remain a
separate zero-copy optimization; they do not affect the verified hardware MFT
encoding path above.
