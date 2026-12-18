from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path


def _env(name: str, default: str = "") -> str:
    value = os.getenv(name)
    if value is not None:
        return value
    legacy_name = f"RC_{name.removeprefix('BESIRO_')}"
    return os.getenv(legacy_name, default)


@dataclass(frozen=True, slots=True)
class Settings:
    database_path: Path
    registration_secret: str
    turn_secret: str
    turn_urls: tuple[str, ...]
    turn_ttl_seconds: int
    user_token_ttl_seconds: int = 30 * 24 * 60 * 60
    max_message_bytes: int = 262144
    auth_timeout_seconds: float = 10
    database_backend: str = "sqlite"
    mysql_host: str = "127.0.0.1"
    mysql_port: int = 3306
    mysql_user: str = "besiro_controller"
    mysql_password: str = ""
    mysql_database: str = "besiro_controller"

    @classmethod
    def from_env(cls) -> "Settings":
        turn_urls = tuple(
            value.strip()
            for value in _env("BESIRO_TURN_URLS").split(",")
            if value.strip()
        )
        return cls(
            database_path=Path(_env("BESIRO_DATABASE_PATH", "data/signaling.db")),
            registration_secret=_env(
                "BESIRO_REGISTRATION_SECRET", "change-me"
            ),
            turn_secret=_env("BESIRO_TURN_SECRET"),
            turn_urls=turn_urls,
            turn_ttl_seconds=int(_env("BESIRO_TURN_TTL_SECONDS", "600")),
            user_token_ttl_seconds=int(
                _env(
                    "BESIRO_USER_TOKEN_TTL_SECONDS",
                    str(30 * 24 * 60 * 60),
                )
            ),
            max_message_bytes=int(
                _env("BESIRO_MAX_MESSAGE_BYTES", "262144")
            ),
            auth_timeout_seconds=float(
                _env("BESIRO_AUTH_TIMEOUT_SECONDS", "10")
            ),
            database_backend=_env(
                "BESIRO_DATABASE_BACKEND", "sqlite"
            ).lower(),
            mysql_host=_env("BESIRO_MYSQL_HOST", "127.0.0.1"),
            mysql_port=int(_env("BESIRO_MYSQL_PORT", "3306")),
            mysql_user=_env("BESIRO_MYSQL_USER", "besiro_controller"),
            mysql_password=_env("BESIRO_MYSQL_PASSWORD"),
            mysql_database=_env("BESIRO_MYSQL_DATABASE", "besiro_controller"),
        )
