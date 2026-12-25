"""Operator login (FR-31, NFR-10)."""

import asyncio
from datetime import datetime, timedelta
from typing import Annotated

from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import delete, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from .deps import BearerToken, Db, hash_token, new_token, utcnow
from .models import Parking, UserAccount, UserParking, UserToken
from .schemas import LoggedInOut, LoginIn
from .status import lock_parking

router = APIRouter(prefix="/api/v1/auth", tags=["operator"])

IDLE_TIMEOUT = timedelta(minutes=15)
MAX_WRONG_PASSWORDS = 5
LOCK_TIME = timedelta(minutes=5)

_hasher = PasswordHasher()
# Checked for unknown logins, so that the answer takes the same time.
_NO_USER_HASH = _hasher.hash("no such user")


def hash_password(password: str) -> str:
    return _hasher.hash(password)


def _password_matches(password_hash: str, password: str) -> bool:
    try:
        return _hasher.verify(password_hash, password)
    except VerifyMismatchError:
        return False


@router.post("/login")
async def login(body: LoginIn, db: Db) -> LoggedInOut:
    now = utcnow()
    user = await db.scalar(
        select(UserAccount).where(UserAccount.login == body.login).with_for_update()
    )
    if user and user.locked_until and user.locked_until > now:
        raise HTTPException(429, "Слишком много попыток. Попробуйте через 5 минут.")
    # Slow on purpose, so it runs outside the event loop.
    correct = await asyncio.to_thread(
        _password_matches, user.password_hash if user else _NO_USER_HASH, body.password
    )
    if user is None or not correct:
        if user:
            user.failed_attempts += 1
            if user.failed_attempts >= MAX_WRONG_PASSWORDS:
                user.failed_attempts, user.locked_until = 0, now + LOCK_TIME
            await db.commit()
        raise HTTPException(401, "Неверный логин или пароль.")

    user.failed_attempts, user.locked_until = 0, None
    await db.execute(delete(UserToken).where(UserToken.last_used_at < now - IDLE_TIMEOUT))
    token = new_token()
    db.add(UserToken(token_hash=hash_token(token), user_id=user.id, last_used_at=now))
    parking_ids = await db.scalars(
        select(UserParking.parking_id)
        .where(UserParking.user_id == user.id)
        .order_by(UserParking.parking_id)
    )
    out = LoggedInOut(token=token, parking_ids=list(parking_ids))
    await db.commit()
    return out


async def find_operator(db: AsyncSession, token: str, now: datetime) -> UserAccount | None:
    """Does not count as activity, so an open live channel cannot keep a session alive."""
    return await db.scalar(
        select(UserAccount)
        .join(UserToken)
        .where(
            UserToken.token_hash == hash_token(token), UserToken.last_used_at > now - IDLE_TIMEOUT
        )
    )


async def _operator(db: Db, token: BearerToken) -> UserAccount:
    now = utcnow()
    user = await find_operator(db, token, now)
    if user is None:
        raise HTTPException(401, "Сессия закончилась. Войдите снова.")
    await db.execute(
        update(UserToken).where(UserToken.token_hash == hash_token(token)).values(last_used_at=now)
    )
    await db.commit()
    return user


CurrentOperator = Annotated[UserAccount, Depends(_operator)]


@router.post("/logout", status_code=204)
async def logout(user: CurrentOperator, token: BearerToken, db: Db) -> None:
    await db.execute(delete(UserToken).where(UserToken.token_hash == hash_token(token)))
    await db.commit()


async def has_access(db: AsyncSession, user: UserAccount, parking_id: int) -> bool:
    return await db.get(UserParking, (user.id, parking_id)) is not None


async def require_access(db: AsyncSession, user: UserAccount, parking_id: int | None) -> None:
    if parking_id is None or not await has_access(db, user, parking_id):
        raise HTTPException(403, "Нет доступа к этой парковке.")


async def lock_with_access(db: AsyncSession, user: UserAccount, parking_id: int | None) -> Parking:
    """Every change by an operator starts with this."""
    await require_access(db, user, parking_id)
    return await lock_parking(db, parking_id)
