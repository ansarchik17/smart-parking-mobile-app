"""What request handlers need: database, hub, and who is calling."""

import hashlib
import secrets
from collections.abc import AsyncIterator
from datetime import UTC, datetime
from typing import Annotated

from fastapi import Depends, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from .config import Settings
from .models import Device, Driver, DriverToken
from .realtime import Hub


def utcnow() -> datetime:
    return datetime.now(UTC)


def new_token() -> str:
    return secrets.token_urlsafe(32)


def hash_token(token: str) -> str:
    """Tokens are long and random, so a plain hash is enough to store them."""
    return hashlib.sha256(token.encode()).hexdigest()


async def _db(request: Request) -> AsyncIterator[AsyncSession]:
    async with request.app.state.sessionmaker() as db:
        yield db


def _hub(request: Request) -> Hub:
    return request.app.state.hub


def _settings(request: Request) -> Settings:
    return request.app.state.settings


Db = Annotated[AsyncSession, Depends(_db)]
HubDep = Annotated[Hub, Depends(_hub)]
SettingsDep = Annotated[Settings, Depends(_settings)]


_bearer_scheme = HTTPBearer(auto_error=False, description="Токен из ответа на вход")


def bearer(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer_scheme)],
) -> str:
    if credentials is None:
        raise HTTPException(401, "Сначала войдите.")
    return credentials.credentials


BearerToken = Annotated[str, Depends(bearer)]


async def find_driver(db: AsyncSession, token: str) -> Driver | None:
    return await db.scalar(
        select(Driver).join(DriverToken).where(DriverToken.token_hash == hash_token(token))
    )


async def _driver(db: Db, token: BearerToken) -> Driver:
    driver = await find_driver(db, token)
    if driver is None:
        raise HTTPException(401, "Сначала войдите по номеру.")
    return driver


async def _device(db: Db, token: BearerToken) -> Device:
    device = await db.scalar(select(Device).where(Device.token_hash == hash_token(token)))
    if device is None:
        raise HTTPException(401, "Unknown device token")
    return device


CurrentDriver = Annotated[Driver, Depends(_driver)]
CurrentDevice = Annotated[Device, Depends(_device)]
