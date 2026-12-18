# Besiro Adaptive Media Engine

## Goal

Build a low-latency screen transport for interactive remote control. The engine
must keep input responsive under packet loss, avoid encoding static pixels, use
hardware encoders where available, and recover quality gradually after
congestion.

This is our own engine. It must not copy ToDesk's ZeroSync name, branding or
proprietary implementation.

## Correct mental model

Remote-control screen content differs from camera video:

- Most of the desktop can remain unchanged between frames.
- Windows reports changed and moved desktop regions through DXGI Desktop
  Duplication.
- H.264, H.265 and AV1 already compress unchanged regions with inter-frame
  prediction, so a video stream does not normally resend every full frame.
- DXGI dirty and move rectangles still matter because they reduce capture,
  texture upload, encoding and CPU/GPU work. They also enable a custom
  tile/delta protocol when a video codec is unavailable.

The target is therefore "screen-aware capture plus temporal video compression
plus a network feedback loop", not a new codec built entirely from scratch.

## Implemented foundation

The current change adds a receiver-to-sender control loop:

```text
controller WebRTC inbound stats
  -> packet loss, RTT, network jitter, delivered FPS, bitrate
  -> encrypted mediaFeedback message
  -> host adaptive policy
  -> sender maxBitrate / maxFramerate
```

The policy reacts quickly when latency or loss rises and recovers in steps after
two healthy samples. It shows `弱网保护`, `均衡` or `高清` in session telemetry.
Users can disable the policy in Settings.

WebRTC congestion control remains active underneath this policy. The policy
sets an upper bound; it does not replace WebRTC's own bandwidth estimator.

## Native DXGI phase

The next native milestone is a Windows capture adapter with this ownership:

```text
IDXGIOutputDuplication
  -> AcquireNextFrame
  -> GetFrameDirtyRects
  -> GetFrameMoveRects
  -> merge and classify regions
  -> capture/upload only required tiles
  -> Media Foundation hardware H.264
  -> WebRTC or encrypted custom transport
```

The adapter must expose both pixels and region metadata:

```text
frame(capture_time, desktop_size, dirty_rects[], move_rects[], pointer)
tile(view_id, x, y, width, height, sequence, changed_pixels)
```

Required behavior:

- Keep the duplicated output and D3D11 device on one dedicated media thread.
- Treat `DXGI_ERROR_ACCESS_LOST` as a recoverable desktop-switch event.
- Merge overlapping dirty rectangles and coalesce small rectangles.
- Send a periodic keyframe or full refresh to repair lost state.
- Preserve screen readability; reduce update rate before aggressively reducing
  resolution.
- Record capture, upload, encode, send and decode timestamps separately.
- Recreate the output duplication and D3D device when duplication is lost.

## Native hardware encoder probe

The Windows-only native module under `app/native/media_engine` now owns one MTA
COM media thread for:

```text
IDXGIOutputDuplication
  -> ID3D11VideoProcessor (BGRA -> NV12)
  -> asynchronous hardware H.264 MFT
  -> Annex-B access-unit callback
```

It uses a bounded NV12 texture pool, keeps only the newest pending frame,
protects the D3D11 device for MFT multithreading, configures low-latency CBR
without B-frames, and exposes capture/convert/encode timings separately.

Build and run the native probe:

```powershell
powershell -ExecutionPolicy Bypass -File .\app\tool\build_media_engine.ps1
.\app\build\media_engine\besiro_media_probe.exe 8
```

The current WebRTC dependency does not expose a custom `VideoEncoderFactory`.
Its `libwebrtc.dll` imports only basic Media Foundation allocation functions,
not `MFTEnumEx` or the Media Foundation encoder interfaces. Therefore the MFT
access-unit stream cannot yet be inserted into the existing RTP media track
without replacing or forking that WebRTC binary. The native module is kept
behind an explicit C ABI while this integration point is resolved.

## Latency budget

Do not advertise a single end-to-end latency. Measure and report each stage.

```text
capture -> region processing -> upload -> encode -> network -> jitter -> decode
        -> render -> input path -> host injection
```

The product target is below 100 ms glass-to-glass on a healthy public network,
with interactive 1080p at up to 60 FPS on a native-60Hz display. The adaptive
policy must reduce frame rate only when the capture, encoder, CPU/GPU or network
stage cannot sustain the target. LAN P2P can be much lower latency, but public
WAN latency includes physical distance and routing delay.

## Delivery order

1. Adaptive media feedback and sender policy (implemented).
2. DXGI capture/region probe and benchmark on Windows.
3. Media Foundation hardware encoder on a dedicated COM media thread.
4. Tile/delta fallback and periodic repair frames.
5. Fold the native capture source into the primary WebRTC media path.
6. Long-duration soak, network impairment and accessibility validation.
