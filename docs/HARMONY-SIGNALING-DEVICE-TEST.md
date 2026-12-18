# HarmonyOS signaling device test

Date: 2026-12-03

## Environment

- Controller: HarmonyOS NEXT, Huawei Mate 60 Pro
- HDC target: `YOUR_DEVICE_ID`
- Host: Windows 11 x64
- Signaling: self-hosted Besiro signaling server
- Client bundle: `com.besiro.remote` version `0.8.0` (`14`)

## Result

Passed.

1. The HarmonyOS client enrolled automatically and appeared online with its
   existing nine-digit device ID and eight-character link key.
2. The Windows host appeared automatically in the HarmonyOS online-device list.
3. A session request using the Windows device ID and link key reached the host
   through the signaling server.
4. The host accepted the session and negotiated H.264 media through WebRTC.
5. The HarmonyOS client displayed the full Windows desktop.
6. A touch-generated mouse event moved the remote Windows pointer, confirming
   the control DataChannel input path.

## Observed media statistics

The HarmonyOS in-session overlay reported:

- Codec: H.264
- Initial landscape session: approximately 45 FPS, 13 ms, 1.6 Mbps
- Later portrait/static desktop: approximately 23-29 FPS, 5-6 ms, 0.7 Mbps

The FPS variation is expected when the desktop is mostly static and when the
controller orientation changes.

## Notes

- No legacy one-time code or direct TCP host path was used.

## Hardware MFT proof

The active Windows process emitted a dedicated encoder trace while the
HarmonyOS session was displaying video:

- The custom encoder enumerated with `MFT_ENUM_FLAG_HARDWARE`.
- It selected the Intel MFT with hardware vendor ID `VEN_8086`.
- It successfully activated `Intel Quick Sync Video H.264 Encoder MFT`.
- The activated transform reported `MF_TRANSFORM_ASYNC=1`.
- It bound the transform to the D3D11 device on
  `Intel(r) UHD Graphics 770`.
- It initialized NV12 input and H.264 output.
- The custom encoder callback continuously emitted encoded frames with
  increasing counts and timestamps.

Device screenshots and hardware traces are kept outside version control because
they may contain personal desktop data.
