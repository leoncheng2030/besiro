from __future__ import annotations

import asyncio
import json
import sys

import websockets


async def authenticate(websocket, device_id: str, token: str) -> None:
    await websocket.send(
        json.dumps(
            {
                "type": "auth",
                "payload": {"device_id": device_id, "token": token},
            }
        )
    )
    message = json.loads(await websocket.recv())
    if message.get("type") != "auth.ok":
        raise RuntimeError(f"Authentication failed: {message}")


async def main(
    websocket_url: str,
    controller_id: str,
    controller_token: str,
    host_id: str,
    host_token: str,
) -> None:
    async with websockets.connect(websocket_url) as controller:
        async with websockets.connect(websocket_url) as host:
            await authenticate(controller, controller_id, controller_token)
            await authenticate(host, host_id, host_token)

            await controller.send(
                json.dumps({"type": "presence.list", "payload": {}})
            )
            presence = json.loads(await controller.recv())
            if (
                presence["type"] != "presence.list"
                or host_id
                not in {
                    device["device_id"]
                    for device in presence["payload"]["devices"]
                }
            ):
                raise RuntimeError(f"Presence listing failed: {presence}")

            await controller.send(
                json.dumps(
                    {
                        "type": "session.request",
                        "payload": {"target_device_id": host_id},
                    }
                )
            )
            invite = json.loads(await host.recv())
            ringing = json.loads(await controller.recv())
            if invite["type"] != "session.invite":
                raise RuntimeError(f"Invite failed: {invite}")
            if ringing["type"] != "session.ringing":
                raise RuntimeError(f"Ringing failed: {ringing}")
            session_id = invite["payload"]["session_id"]

            await host.send(
                json.dumps(
                    {
                        "type": "session.accept",
                        "payload": {"session_id": session_id},
                    }
                )
            )
            accepted_host = json.loads(await host.recv())
            accepted_controller = json.loads(await controller.recv())
            if (
                accepted_host["type"] != "session.accepted"
                or accepted_controller["type"] != "session.accepted"
            ):
                raise RuntimeError("Session acceptance failed")

            await controller.send(
                json.dumps(
                    {
                        "type": "session.signal",
                        "payload": {
                            "session_id": session_id,
                            "signal_type": "offer",
                            "payload": {"sdp": "v=0", "type": "offer"},
                        },
                    }
                )
            )
            signal = json.loads(await host.recv())
            if (
                signal["type"] != "session.signal"
                or signal["payload"]["from_device_id"] != controller_id
            ):
                raise RuntimeError(f"Signal relay failed: {signal}")

    print("REMOTE_SIGNALING_OK")


if __name__ == "__main__":
    if len(sys.argv) != 6:
        raise SystemExit(
            "usage: remote_smoke_test.py URL CONTROLLER_ID CONTROLLER_TOKEN "
            "HOST_ID HOST_TOKEN"
        )
    asyncio.run(main(*sys.argv[1:]))
