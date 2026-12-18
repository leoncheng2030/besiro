from __future__ import annotations

from pydantic import BaseModel, Field


class RegisterUserRequest(BaseModel):
    username: str = Field(
        min_length=3,
        max_length=32,
        pattern=r"^[A-Za-z0-9_.-]+$",
    )
    password: str = Field(min_length=8, max_length=128)
    display_name: str = Field(default="", max_length=80)


class LoginRequest(BaseModel):
    username: str = Field(min_length=1, max_length=32)
    password: str = Field(min_length=1, max_length=128)


class UserProfile(BaseModel):
    user_id: str
    username: str
    display_name: str


class UserAuthResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    expires_at: int
    user: UserProfile


class BindDeviceRequest(BaseModel):
    device_id: str = Field(min_length=8, max_length=128)
    device_token: str = Field(min_length=16, max_length=512)


class RegisterDeviceRequest(BaseModel):
    device_id: str = Field(min_length=8, max_length=128, pattern=r"^[A-Za-z0-9_-]+$")
    display_name: str = Field(min_length=1, max_length=80)
    public_key: str = Field(min_length=16, max_length=4096)


class EnrollDeviceRequest(BaseModel):
    display_name: str = Field(min_length=1, max_length=80)
    public_key: str = Field(min_length=16, max_length=4096)


class RegisterDeviceResponse(BaseModel):
    device_id: str
    display_name: str
    token: str
    link_key: str


class TurnCredentialsResponse(BaseModel):
    username: str
    credential: str
    urls: list[str]
    expires_at: int


class SessionRequest(BaseModel):
    target_device_id: str
    request_id: str | None = None
