from __future__ import annotations

import sqlite3
import threading
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


class Database:
    def __init__(self, path: Path) -> None:
        self.path = path
        self._lock = threading.RLock()
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._connection = sqlite3.connect(
            str(path),
            check_same_thread=False,
        )
        self._connection.row_factory = sqlite3.Row
        self._connection.execute("PRAGMA journal_mode=WAL")
        self._connection.execute("PRAGMA foreign_keys=ON")
        self._initialize()

    def _initialize(self) -> None:
        with self._lock, self._connection:
            self._connection.executescript(
                """
                CREATE TABLE IF NOT EXISTS devices (
                    device_id TEXT PRIMARY KEY,
                    display_name TEXT NOT NULL,
                    public_key TEXT NOT NULL,
                    token_hash TEXT NOT NULL UNIQUE,
                    link_key_hash TEXT NOT NULL DEFAULT '',
                    owner_user_id TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS users (
                    user_id TEXT PRIMARY KEY,
                    username TEXT NOT NULL,
                    username_normalized TEXT NOT NULL UNIQUE,
                    display_name TEXT NOT NULL,
                    password_hash TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS user_tokens (
                    token_hash TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    expires_at INTEGER NOT NULL,
                    created_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS sessions (
                    session_id TEXT PRIMARY KEY,
                    host_id TEXT NOT NULL,
                    controller_id TEXT NOT NULL,
                    state TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS audit_events (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    event_type TEXT NOT NULL,
                    device_id TEXT,
                    session_id TEXT,
                    remote_address TEXT,
                    created_at TEXT NOT NULL
                );
                """
            )
            columns = {
                row["name"]
                for row in self._connection.execute("PRAGMA table_info(devices)")
            }
            if "link_key_hash" not in columns:
                self._connection.execute(
                    "ALTER TABLE devices ADD COLUMN "
                    "link_key_hash TEXT NOT NULL DEFAULT ''"
                )
            if "owner_user_id" not in columns:
                self._connection.execute(
                    "ALTER TABLE devices ADD COLUMN owner_user_id TEXT"
                )
            self._connection.execute(
                "CREATE UNIQUE INDEX IF NOT EXISTS "
                "devices_link_key_hash_idx ON devices(link_key_hash) "
                "WHERE link_key_hash <> ''"
            )

    def upsert_device(
        self,
        device_id: str,
        display_name: str,
        public_key: str,
        token_hash: str,
        link_key_hash: str,
        owner_user_id: str | None = None,
    ) -> None:
        now = utc_now()
        with self._lock, self._connection:
            self._connection.execute(
                """
                INSERT INTO devices (
                    device_id, display_name, public_key, token_hash, link_key_hash,
                    owner_user_id, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(device_id) DO UPDATE SET
                    display_name = excluded.display_name,
                    public_key = excluded.public_key,
                    token_hash = excluded.token_hash,
                    link_key_hash = excluded.link_key_hash,
                    owner_user_id = COALESCE(
                        excluded.owner_user_id,
                        devices.owner_user_id
                    ),
                    updated_at = excluded.updated_at
                """,
                (
                    device_id,
                    display_name,
                    public_key,
                    token_hash,
                    link_key_hash,
                    owner_user_id,
                    now,
                    now,
                ),
            )

    def authenticate_device(self, device_id: str, token_hash: str) -> dict | None:
        with self._lock:
            row = self._connection.execute(
                """
                SELECT device_id, display_name, public_key, token_hash,
                       owner_user_id,
                       created_at, updated_at
                FROM devices
                WHERE device_id = ? AND token_hash = ?
                """,
                (device_id, token_hash),
            ).fetchone()
        return dict(row) if row else None

    def get_device(self, device_id: str) -> dict | None:
        with self._lock:
            row = self._connection.execute(
                """
                SELECT device_id, display_name, public_key, owner_user_id,
                       created_at, updated_at
                FROM devices WHERE device_id = ?
                """,
                (device_id,),
            ).fetchone()
        return dict(row) if row else None

    def authenticate_link_key(self, device_id: str, link_key_hash: str) -> bool:
        if not link_key_hash:
            return False
        with self._lock:
            row = self._connection.execute(
                """
                SELECT 1
                FROM devices
                WHERE device_id = ?
                  AND link_key_hash = ?
                  AND link_key_hash <> ''
                """,
                (device_id, link_key_hash),
            ).fetchone()
        return row is not None

    def bind_device(
        self,
        device_id: str,
        token_hash: str,
        user_id: str,
    ) -> str:
        with self._lock, self._connection:
            row = self._connection.execute(
                """
                SELECT owner_user_id
                FROM devices
                WHERE device_id = ? AND token_hash = ?
                """,
                (device_id, token_hash),
            ).fetchone()
            if row is None:
                return "invalid"
            owner_user_id = row["owner_user_id"]
            if owner_user_id not in (None, "", user_id):
                return "conflict"
            self._connection.execute(
                """
                UPDATE devices
                SET owner_user_id = ?, updated_at = ?
                WHERE device_id = ?
                """,
                (user_id, utc_now(), device_id),
            )
        return "bound"

    def create_user(
        self,
        user_id: str,
        username: str,
        display_name: str,
        password_hash: str,
    ) -> bool:
        now = utc_now()
        normalized = username.casefold()
        try:
            with self._lock, self._connection:
                self._connection.execute(
                    """
                    INSERT INTO users (
                        user_id, username, username_normalized, display_name,
                        password_hash, created_at, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        user_id,
                        username,
                        normalized,
                        display_name or username,
                        password_hash,
                        now,
                        now,
                    ),
                )
        except sqlite3.IntegrityError:
            return False
        return True

    def get_user_by_username(self, username: str) -> dict | None:
        with self._lock:
            row = self._connection.execute(
                """
                SELECT user_id, username, display_name, password_hash,
                       created_at, updated_at
                FROM users
                WHERE username_normalized = ?
                """,
                (username.casefold(),),
            ).fetchone()
        return dict(row) if row else None

    def get_user(self, user_id: str) -> dict | None:
        with self._lock:
            row = self._connection.execute(
                """
                SELECT user_id, username, display_name, created_at, updated_at
                FROM users
                WHERE user_id = ?
                """,
                (user_id,),
            ).fetchone()
        return dict(row) if row else None

    def create_user_token(
        self,
        token_hash: str,
        user_id: str,
        expires_at: int,
    ) -> None:
        with self._lock, self._connection:
            self._connection.execute(
                """
                INSERT INTO user_tokens (token_hash, user_id, expires_at, created_at)
                VALUES (?, ?, ?, ?)
                """,
                (token_hash, user_id, expires_at, utc_now()),
            )

    def authenticate_user_token(self, token_hash: str) -> dict | None:
        now = int(datetime.now(timezone.utc).timestamp())
        with self._lock, self._connection:
            self._connection.execute(
                "DELETE FROM user_tokens WHERE expires_at <= ?",
                (now,),
            )
            row = self._connection.execute(
                """
                SELECT u.user_id, u.username, u.display_name
                FROM user_tokens t
                JOIN users u ON u.user_id = t.user_id
                WHERE t.token_hash = ? AND t.expires_at > ?
                """,
                (token_hash, now),
            ).fetchone()
        return dict(row) if row else None

    def online_device_ids_for_user(self, user_id: str) -> set[str]:
        with self._lock:
            rows = self._connection.execute(
                """
                SELECT device_id
                FROM devices
                WHERE owner_user_id = ?
                """,
                (user_id,),
            ).fetchall()
        return {row["device_id"] for row in rows}

    def create_session(
        self,
        session_id: str,
        host_id: str,
        controller_id: str,
    ) -> None:
        now = utc_now()
        with self._lock, self._connection:
            self._connection.execute(
                """
                INSERT INTO sessions (
                    session_id, host_id, controller_id, state, created_at, updated_at
                ) VALUES (?, ?, ?, 'ringing', ?, ?)
                """,
                (session_id, host_id, controller_id, now, now),
            )

    def update_session(self, session_id: str, state: str) -> None:
        with self._lock, self._connection:
            self._connection.execute(
                "UPDATE sessions SET state = ?, updated_at = ? WHERE session_id = ?",
                (state, utc_now(), session_id),
            )

    def audit(
        self,
        event_type: str,
        *,
        device_id: str | None = None,
        session_id: str | None = None,
        remote_address: str | None = None,
    ) -> None:
        with self._lock, self._connection:
            self._connection.execute(
                """
                INSERT INTO audit_events (
                    event_type, device_id, session_id, remote_address, created_at
                ) VALUES (?, ?, ?, ?, ?)
                """,
                (event_type, device_id, session_id, remote_address, utc_now()),
            )

    def close(self) -> None:
        with self._lock:
            self._connection.close()


class MySQLDatabase:
    def __init__(
        self,
        host: str,
        port: int,
        user: str,
        password: str,
        database: str,
    ) -> None:
        import mysql.connector

        self._mysql = mysql.connector
        self._lock = threading.RLock()
        self._config = {
            "host": host,
            "port": port,
            "user": user,
            "password": password,
            "database": database,
            "charset": "utf8mb4",
            "collation": "utf8mb4_unicode_ci",
            "autocommit": False,
            "connection_timeout": 10,
            "ssl_disabled": False,
            "tls_versions": ["TLSv1.2", "TLSv1.3"],
        }
        self._initialize()

    @contextmanager
    def _cursor(self, *, commit: bool = False):
        connection = self._mysql.connect(**self._config)
        cursor = connection.cursor(dictionary=True)
        try:
            yield cursor
            if commit:
                connection.commit()
        except Exception:
            if commit:
                connection.rollback()
            raise
        finally:
            cursor.close()
            connection.close()

    def _initialize(self) -> None:
        with self._lock, self._cursor(commit=True) as cursor:
            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS devices (
                    device_id VARCHAR(128) PRIMARY KEY,
                    display_name VARCHAR(80) NOT NULL,
                    public_key TEXT NOT NULL,
                    token_hash CHAR(64) NOT NULL UNIQUE,
                    link_key_hash CHAR(64) NOT NULL DEFAULT '',
                    owner_user_id VARCHAR(64) NULL,
                    created_at VARCHAR(40) NOT NULL,
                    updated_at VARCHAR(40) NOT NULL,
                    INDEX devices_owner_idx (owner_user_id),
                    UNIQUE KEY devices_link_key_idx (link_key_hash)
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
                """
            )
            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS users (
                    user_id VARCHAR(64) PRIMARY KEY,
                    username VARCHAR(32) NOT NULL,
                    username_normalized VARCHAR(32) NOT NULL UNIQUE,
                    display_name VARCHAR(80) NOT NULL,
                    password_hash TEXT NOT NULL,
                    created_at VARCHAR(40) NOT NULL,
                    updated_at VARCHAR(40) NOT NULL
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
                """
            )
            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS user_tokens (
                    token_hash CHAR(64) PRIMARY KEY,
                    user_id VARCHAR(64) NOT NULL,
                    expires_at BIGINT NOT NULL,
                    created_at VARCHAR(40) NOT NULL,
                    INDEX user_tokens_user_idx (user_id),
                    INDEX user_tokens_expiry_idx (expires_at)
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
                """
            )
            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS sessions (
                    session_id VARCHAR(64) PRIMARY KEY,
                    host_id VARCHAR(128) NOT NULL,
                    controller_id VARCHAR(128) NOT NULL,
                    state VARCHAR(32) NOT NULL,
                    created_at VARCHAR(40) NOT NULL,
                    updated_at VARCHAR(40) NOT NULL
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
                """
            )
            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS audit_events (
                    id BIGINT PRIMARY KEY AUTO_INCREMENT,
                    event_type VARCHAR(80) NOT NULL,
                    device_id VARCHAR(128) NULL,
                    session_id VARCHAR(64) NULL,
                    remote_address VARCHAR(128) NULL,
                    created_at VARCHAR(40) NOT NULL,
                    INDEX audit_events_type_idx (event_type),
                    INDEX audit_events_device_idx (device_id)
                ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
                """
            )

    def upsert_device(
        self,
        device_id: str,
        display_name: str,
        public_key: str,
        token_hash: str,
        link_key_hash: str,
        owner_user_id: str | None = None,
    ) -> None:
        now = utc_now()
        with self._lock, self._cursor(commit=True) as cursor:
            cursor.execute(
                """
                INSERT INTO devices (
                    device_id, display_name, public_key, token_hash,
                    link_key_hash, owner_user_id, created_at, updated_at
                ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
                ON DUPLICATE KEY UPDATE
                    display_name = VALUES(display_name),
                    public_key = VALUES(public_key),
                    token_hash = VALUES(token_hash),
                    link_key_hash = VALUES(link_key_hash),
                    owner_user_id = COALESCE(
                        VALUES(owner_user_id),
                        owner_user_id
                    ),
                    updated_at = VALUES(updated_at)
                """,
                (
                    device_id,
                    display_name,
                    public_key,
                    token_hash,
                    link_key_hash,
                    owner_user_id,
                    now,
                    now,
                ),
            )

    def authenticate_device(self, device_id: str, token_hash: str) -> dict | None:
        with self._lock, self._cursor() as cursor:
            cursor.execute(
                """
                SELECT device_id, display_name, public_key, token_hash,
                       owner_user_id, created_at, updated_at
                FROM devices
                WHERE device_id = %s AND token_hash = %s
                """,
                (device_id, token_hash),
            )
            row = cursor.fetchone()
        return row

    def get_device(self, device_id: str) -> dict | None:
        with self._lock, self._cursor() as cursor:
            cursor.execute(
                """
                SELECT device_id, display_name, public_key, owner_user_id,
                       created_at, updated_at
                FROM devices WHERE device_id = %s
                """,
                (device_id,),
            )
            row = cursor.fetchone()
        return row

    def authenticate_link_key(self, device_id: str, link_key_hash: str) -> bool:
        if not link_key_hash:
            return False
        with self._lock, self._cursor() as cursor:
            cursor.execute(
                """
                SELECT 1
                FROM devices
                WHERE device_id = %s
                  AND link_key_hash = %s
                  AND link_key_hash <> ''
                """,
                (device_id, link_key_hash),
            )
            return cursor.fetchone() is not None

    def bind_device(
        self,
        device_id: str,
        token_hash: str,
        user_id: str,
    ) -> str:
        with self._lock, self._cursor(commit=True) as cursor:
            cursor.execute(
                """
                SELECT owner_user_id
                FROM devices
                WHERE device_id = %s AND token_hash = %s
                FOR UPDATE
                """,
                (device_id, token_hash),
            )
            row = cursor.fetchone()
            if row is None:
                return "invalid"
            owner_user_id = row["owner_user_id"]
            if owner_user_id not in (None, "", user_id):
                return "conflict"
            cursor.execute(
                """
                UPDATE devices
                SET owner_user_id = %s, updated_at = %s
                WHERE device_id = %s
                """,
                (user_id, utc_now(), device_id),
            )
        return "bound"

    def create_user(
        self,
        user_id: str,
        username: str,
        display_name: str,
        password_hash: str,
    ) -> bool:
        now = utc_now()
        try:
            with self._lock, self._cursor(commit=True) as cursor:
                cursor.execute(
                    """
                    INSERT INTO users (
                        user_id, username, username_normalized, display_name,
                        password_hash, created_at, updated_at
                    ) VALUES (%s, %s, %s, %s, %s, %s, %s)
                    """,
                    (
                        user_id,
                        username,
                        username.casefold(),
                        display_name or username,
                        password_hash,
                        now,
                        now,
                    ),
                )
        except self._mysql.IntegrityError:
            return False
        return True

    def get_user_by_username(self, username: str) -> dict | None:
        with self._lock, self._cursor() as cursor:
            cursor.execute(
                """
                SELECT user_id, username, display_name, password_hash,
                       created_at, updated_at
                FROM users
                WHERE username_normalized = %s
                """,
                (username.casefold(),),
            )
            return cursor.fetchone()

    def get_user(self, user_id: str) -> dict | None:
        with self._lock, self._cursor() as cursor:
            cursor.execute(
                """
                SELECT user_id, username, display_name, created_at, updated_at
                FROM users
                WHERE user_id = %s
                """,
                (user_id,),
            )
            return cursor.fetchone()

    def create_user_token(
        self,
        token_hash: str,
        user_id: str,
        expires_at: int,
    ) -> None:
        with self._lock, self._cursor(commit=True) as cursor:
            cursor.execute(
                """
                INSERT INTO user_tokens (
                    token_hash, user_id, expires_at, created_at
                ) VALUES (%s, %s, %s, %s)
                """,
                (token_hash, user_id, expires_at, utc_now()),
            )

    def authenticate_user_token(self, token_hash: str) -> dict | None:
        now = int(datetime.now(timezone.utc).timestamp())
        with self._lock, self._cursor(commit=True) as cursor:
            cursor.execute(
                "DELETE FROM user_tokens WHERE expires_at <= %s",
                (now,),
            )
            cursor.execute(
                """
                SELECT u.user_id, u.username, u.display_name
                FROM user_tokens t
                JOIN users u ON u.user_id = t.user_id
                WHERE t.token_hash = %s AND t.expires_at > %s
                """,
                (token_hash, now),
            )
            return cursor.fetchone()

    def online_device_ids_for_user(self, user_id: str) -> set[str]:
        with self._lock, self._cursor() as cursor:
            cursor.execute(
                "SELECT device_id FROM devices WHERE owner_user_id = %s",
                (user_id,),
            )
            return {row["device_id"] for row in cursor.fetchall()}

    def create_session(
        self,
        session_id: str,
        host_id: str,
        controller_id: str,
    ) -> None:
        now = utc_now()
        with self._lock, self._cursor(commit=True) as cursor:
            cursor.execute(
                """
                INSERT INTO sessions (
                    session_id, host_id, controller_id, state,
                    created_at, updated_at
                ) VALUES (%s, %s, %s, 'ringing', %s, %s)
                """,
                (session_id, host_id, controller_id, now, now),
            )

    def update_session(self, session_id: str, state: str) -> None:
        with self._lock, self._cursor(commit=True) as cursor:
            cursor.execute(
                """
                UPDATE sessions
                SET state = %s, updated_at = %s
                WHERE session_id = %s
                """,
                (state, utc_now(), session_id),
            )

    def audit(
        self,
        event_type: str,
        *,
        device_id: str | None = None,
        session_id: str | None = None,
        remote_address: str | None = None,
    ) -> None:
        with self._lock, self._cursor(commit=True) as cursor:
            cursor.execute(
                """
                INSERT INTO audit_events (
                    event_type, device_id, session_id,
                    remote_address, created_at
                ) VALUES (%s, %s, %s, %s, %s)
                """,
                (
                    event_type,
                    device_id,
                    session_id,
                    remote_address,
                    utc_now(),
                ),
            )

    def close(self) -> None:
        pass
