Besiro for Windows
=====================

Besiro is an early self-hosted remote desktop build.

Quick start

1. Run besiro.exe.
2. Wait for the app to connect to the signaling server automatically.
3. Share the displayed nine-digit device ID and eight-character link key.
4. Approve incoming session requests on the controlled Windows device.

No inbound Windows port or firewall rule is required. The signaling server
exchanges session authorization, SDP and ICE only; WebRTC carries the media and
uses TURN when a direct ICE path is unavailable.

This build is not digitally signed yet. Do not use it as an unattended public
service until code signing and security review are complete.
