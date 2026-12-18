from __future__ import annotations

from pathlib import Path

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app


def test_settings_accept_legacy_rc_environment(monkeypatch) -> None:
    monkeypatch.setenv("RC_REGISTRATION_SECRET", "legacy-secret")
    monkeypatch.setenv("RC_TURN_URLS", "turn:legacy.example:3478")
    monkeypatch.setenv("RC_MYSQL_DATABASE", "legacy_database")

    settings = Settings.from_env()

    assert settings.registration_secret == "legacy-secret"
    assert settings.turn_urls == ("turn:legacy.example:3478",)
    assert settings.mysql_database == "legacy_database"


def test_settings_prefer_besiro_environment(monkeypatch) -> None:
    monkeypatch.setenv("RC_REGISTRATION_SECRET", "legacy-secret")
    monkeypatch.setenv("BESIRO_REGISTRATION_SECRET", "new-secret")

    assert Settings.from_env().registration_secret == "new-secret"


def make_client(tmp_path: Path) -> TestClient:
    settings = Settings(
        database_path=tmp_path / "test.db",
        registration_secret="registration-secret",
        turn_secret="turn-secret",
        turn_urls=("turn:turn.example.test:3478?transport=udp",),
        turn_ttl_seconds=600,
        max_message_bytes=262144,
        auth_timeout_seconds=2,
    )
    return TestClient(create_app(settings))


def register(client: TestClient, device_id: str) -> dict:
    response = client.post(
        "/v1/devices/register",
        headers={"X-Registration-Secret": "registration-secret"},
        json={
            "device_id": device_id,
            "display_name": device_id,
            "public_key": "test-public-key-0123456789",
        },
    )
    assert response.status_code == 200
    return response.json()


def register_user(client: TestClient, username: str) -> dict:
    response = client.post(
        "/v1/users/register",
        json={
            "username": username,
            "password": "correct-horse-battery",
            "display_name": f"{username} display",
        },
    )
    assert response.status_code == 200
    return response.json()


def enroll(client: TestClient, display_name: str, user_token: str) -> dict:
    response = client.post(
        "/v1/devices/enroll",
        headers={"Authorization": f"Bearer {user_token}"},
        json={
            "display_name": display_name,
            "public_key": "test-public-key-0123456789",
        },
    )
    assert response.status_code == 200
    return response.json()


def auth(websocket, device_id: str, token: str):
    websocket.send_json(
        {
            "type": "auth",
            "payload": {"device_id": device_id, "token": token},
        }
    )
    message = websocket.receive_json()
    assert message["type"] == "auth.ok"


def test_health_and_turn_credentials(tmp_path: Path) -> None:
    with make_client(tmp_path) as client:
        assert client.get("/healthz").json() == {"status": "ok"}
        credentials = register(client, "device-test-001")
        response = client.get(
            "/v1/turn-credentials",
            headers={"Authorization": f"Bearer {credentials['token']}"},
        )
        assert response.status_code == 200
        body = response.json()
        assert body["urls"] == ["turn:turn.example.test:3478?transport=udp"]
        assert ":" in body["username"]
        assert body["credential"]


def test_device_enrollment_returns_expected_credentials(tmp_path: Path) -> None:
    with make_client(tmp_path) as client:
        user = register_user(client, "owner")
        result = enroll(client, "Auto enrolled device", user["access_token"])

        assert len(result["device_id"]) == 9
        assert result["device_id"].isdigit()
        assert len(result["link_key"]) == 8
        assert result["link_key"].isalnum()
        assert result["token"].startswith(f"{result['device_id']}.")

        with client.websocket_connect("/v1/ws") as socket:
            auth(socket, result["device_id"], result["token"])


def test_user_registration_login_and_duplicate_username(tmp_path: Path) -> None:
    with make_client(tmp_path) as client:
        user = register_user(client, "Alice")
        assert user["user"]["username"] == "Alice"
        assert user["access_token"]

        duplicate = client.post(
            "/v1/users/register",
            json={
                "username": "alice",
                "password": "another-password",
            },
        )
        assert duplicate.status_code == 409

        login = client.post(
            "/v1/users/login",
            json={
                "username": "ALICE",
                "password": "correct-horse-battery",
            },
        )
        assert login.status_code == 200
        assert login.json()["user"]["user_id"] == user["user"]["user_id"]

        bad_login = client.post(
            "/v1/users/login",
            json={"username": "Alice", "password": "wrong-password"},
        )
        assert bad_login.status_code == 401

        me = client.get(
            "/v1/users/me",
            headers={"Authorization": f"Bearer {login.json()['access_token']}"},
        )
        assert me.status_code == 200
        assert me.json()["username"] == "Alice"


def test_existing_device_can_be_bound_to_user(tmp_path: Path) -> None:
    with make_client(tmp_path) as client:
        user = register_user(client, "binder")
        device = register(client, "bind-device-001")
        response = client.post(
            "/v1/devices/bind",
            headers={"Authorization": f"Bearer {user['access_token']}"},
            json={
                "device_id": device["device_id"],
                "device_token": device["token"],
            },
        )
        assert response.status_code == 200
        assert response.json()["bound"] is True

        with client.websocket_connect("/v1/ws") as socket:
            auth(socket, device["device_id"], device["token"])


def test_presence_is_scoped_to_owned_devices(tmp_path: Path) -> None:
    with make_client(tmp_path) as client:
        alice = register_user(client, "alice-owner")
        bob = register_user(client, "bob-owner")
        alice_one = enroll(client, "alice-one", alice["access_token"])
        alice_two = enroll(client, "alice-two", alice["access_token"])
        bob_one = enroll(client, "bob-one", bob["access_token"])

        with client.websocket_connect("/v1/ws") as alice_socket:
            with client.websocket_connect("/v1/ws") as alice_two_socket:
                with client.websocket_connect("/v1/ws") as bob_socket:
                    auth(alice_socket, alice_one["device_id"], alice_one["token"])
                    auth(
                        alice_two_socket,
                        alice_two["device_id"],
                        alice_two["token"],
                    )
                    auth(bob_socket, bob_one["device_id"], bob_one["token"])

                    alice_socket.send_json(
                        {"type": "presence.list", "payload": {}}
                    )
                    presence = alice_socket.receive_json()
                    visible = {
                        device["device_id"]
                        for device in presence["payload"]["devices"]
                    }
                    assert alice_two["device_id"] in visible
                    assert bob_one["device_id"] not in visible
                    assert alice_one["device_id"] not in visible


def test_session_signaling_between_devices(tmp_path: Path) -> None:
    with make_client(tmp_path) as client:
        controller_user = register_user(client, "controller-owner")
        host_user = register_user(client, "host-owner")
        controller_credentials = enroll(
            client,
            "controller-001",
            controller_user["access_token"],
        )
        host_credentials = enroll(
            client,
            "host-device-001",
            host_user["access_token"],
        )
        controller_id = controller_credentials["device_id"]
        host_id = host_credentials["device_id"]

        with client.websocket_connect("/v1/ws") as controller:
            with client.websocket_connect("/v1/ws") as host:
                auth(
                    controller,
                    controller_id,
                    controller_credentials["token"],
                )
                auth(host, host_id, host_credentials["token"])

                controller.send_json(
                    {
                        "type": "session.request",
                        "payload": {
                            "target_device_id": host_id,
                            "link_key": host_credentials["link_key"],
                        },
                    }
                )
                invite = host.receive_json()
                ringing = controller.receive_json()
                assert invite["type"] == "session.invite"
                assert ringing["type"] == "session.ringing"
                assert invite["payload"]["same_account"] is False
                session_id = invite["payload"]["session_id"]

                host.send_json(
                    {
                        "type": "session.accept",
                        "payload": {"session_id": session_id},
                    }
                )
                assert host.receive_json()["type"] == "session.accepted"
                assert controller.receive_json()["type"] == "session.accepted"

                controller.send_json(
                    {
                        "type": "session.signal",
                        "payload": {
                            "session_id": session_id,
                            "signal_type": "offer",
                            "payload": {"sdp": "v=0", "type": "offer"},
                        },
                    }
                )
                signal = host.receive_json()
                assert signal["type"] == "session.signal"
                assert signal["payload"]["from_device_id"] == controller_id

                controller.send_json(
                    {
                        "type": "session.request",
                        "payload": {
                            "target_device_id": host_id,
                            "link_key": "invalid1",
                        },
                    }
                )
                error = controller.receive_json()
                assert error["type"] == "error"
                assert error["payload"]["code"] == "invalid_link_key"


def test_same_account_session_invite_is_flagged(tmp_path: Path) -> None:
    with make_client(tmp_path) as client:
        user = register_user(client, "family-owner")
        controller_credentials = enroll(
            client,
            "phone-controller",
            user["access_token"],
        )
        host_credentials = enroll(
            client,
            "office-host",
            user["access_token"],
        )

        with client.websocket_connect("/v1/ws") as controller:
            with client.websocket_connect("/v1/ws") as host:
                auth(
                    controller,
                    controller_credentials["device_id"],
                    controller_credentials["token"],
                )
                auth(host, host_credentials["device_id"], host_credentials["token"])

                controller.send_json(
                    {
                        "type": "session.request",
                        "payload": {
                            "target_device_id": host_credentials["device_id"],
                            "link_key": host_credentials["link_key"],
                        },
                    }
                )
                invite = host.receive_json()
                ringing = controller.receive_json()

                assert invite["type"] == "session.invite"
                assert invite["payload"]["same_account"] is True
                assert ringing["type"] == "session.ringing"

                host.send_json(
                    {
                        "type": "session.accept",
                        "payload": {
                            "session_id": invite["payload"]["session_id"],
                            "auto_approved": True,
                        },
                    }
                )
                assert host.receive_json()["type"] == "session.accepted"
                assert controller.receive_json()["type"] == "session.accepted"


def test_trusted_controller_can_connect_without_link_key(tmp_path: Path) -> None:
    with make_client(tmp_path) as client:
        user = register_user(client, "trusted-owner")
        controller_credentials = enroll(
            client,
            "trusted-controller",
            user["access_token"],
        )
        host_credentials = enroll(
            client,
            "trusted-host",
            user["access_token"],
        )

        with client.websocket_connect("/v1/ws") as controller:
            with client.websocket_connect("/v1/ws") as host:
                auth(
                    controller,
                    controller_credentials["device_id"],
                    controller_credentials["token"],
                )
                auth(host, host_credentials["device_id"], host_credentials["token"])

                host.send_json(
                    {
                        "type": "trusted_devices.sync",
                        "payload": {
                            "device_ids": [controller_credentials["device_id"]],
                        },
                    }
                )
                host_presence = host.receive_json()
                controller_presence = controller.receive_json()
                assert host_presence["type"] == "presence.list"
                assert controller_presence["type"] == "presence.list"
                trusted_host = next(
                    device
                    for device in controller_presence["payload"]["devices"]
                    if device["device_id"] == host_credentials["device_id"]
                )
                assert trusted_host["trusted"] is True

                controller.send_json(
                    {
                        "type": "session.request",
                        "payload": {
                            "target_device_id": host_credentials["device_id"],
                        },
                    }
                )
                invite = host.receive_json()
                ringing = controller.receive_json()
                assert invite["type"] == "session.invite"
                assert invite["payload"]["trusted"] is True
                assert ringing["type"] == "session.ringing"
                session_id = invite["payload"]["session_id"]

                host.send_json(
                    {
                        "type": "session.accept",
                        "payload": {
                            "session_id": session_id,
                            "auto_approved": True,
                        },
                    }
                )
                assert host.receive_json()["type"] == "session.accepted"
                assert controller.receive_json()["type"] == "session.accepted"


def test_trusted_controller_must_share_host_account(tmp_path: Path) -> None:
    with make_client(tmp_path) as client:
        host_user = register_user(client, "trusted-host-owner")
        other_user = register_user(client, "trusted-other-owner")
        host_credentials = enroll(
            client,
            "private-host",
            host_user["access_token"],
        )
        other_credentials = enroll(
            client,
            "other-controller",
            other_user["access_token"],
        )

        with client.websocket_connect("/v1/ws") as controller:
            with client.websocket_connect("/v1/ws") as host:
                auth(
                    controller,
                    other_credentials["device_id"],
                    other_credentials["token"],
                )
                auth(host, host_credentials["device_id"], host_credentials["token"])

                host.send_json(
                    {
                        "type": "trusted_devices.sync",
                        "payload": {
                            "device_ids": [other_credentials["device_id"]],
                        },
                    }
                )
                assert host.receive_json()["type"] == "presence.list"

                controller.send_json(
                    {
                        "type": "session.request",
                        "payload": {
                            "target_device_id": host_credentials["device_id"],
                        },
                    }
                )
                error = controller.receive_json()
                assert error["type"] == "error"
                assert error["payload"]["code"] == "invalid_link_key"
