"""Driver account and mode B entry and exit (architecture, section 13.2)."""

import asyncio
import secrets
from datetime import timedelta

from fastapi import APIRouter, HTTPException, WebSocket, WebSocketDisconnect
from pydantic import BaseModel, ValidationError
from sqlalchemy import delete, select, update
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.exc import IntegrityError

from . import sessions, sms
from .deps import (
    BearerToken,
    CurrentDriver,
    Db,
    HubDep,
    SettingsDep,
    find_driver,
    hash_token,
    new_token,
    utcnow,
)
from .models import (
    ACTIVE_STATES,
    Driver,
    DriverToken,
    EntryMode,
    Parking,
    ParkingSession,
    SessionState,
    SmsCode,
    Vehicle,
)
from .realtime import stream
from .rules import normalize_phone, normalize_plate
from .schemas import (
    CheckInIn,
    DriverOut,
    SessionOut,
    SignedInOut,
    SmsRequest,
    SmsVerify,
    VehicleIn,
)
from .status import lock_parking

router = APIRouter(prefix="/api/v1", tags=["driver"])

CODE_LIFETIME = timedelta(minutes=5)
RESEND_AFTER = timedelta(seconds=30)
MAX_WRONG_CODES = 3
LOCK_TIME = timedelta(minutes=5)


def _valid_phone(text: str) -> str:
    phone = normalize_phone(text)
    if phone is None:
        raise HTTPException(422, "Проверьте номер телефона.")
    return phone


async def _driver_out(db: Db, driver: Driver) -> DriverOut:
    plate = await db.scalar(select(Vehicle.plate).where(Vehicle.driver_id == driver.id))
    return DriverOut(phone=driver.phone, plate=plate)


# Sign-in


@router.post("/auth/sms", status_code=204)
async def request_sms_code(body: SmsRequest, db: Db, settings: SettingsDep) -> None:
    phone, now = _valid_phone(body.phone), utcnow()
    row = await db.scalar(select(SmsCode).where(SmsCode.phone == phone).with_for_update())
    if row and row.locked_until and row.locked_until > now:
        raise HTTPException(429, "Слишком много неверных кодов. Попробуйте через 5 минут.")
    if row and row.code and now - row.sent_at < RESEND_AFTER:
        raise HTTPException(429, "Код уже отправлен. Новый можно запросить через 30 секунд.")

    code = settings.demo_sms_code or f"{secrets.randbelow(10_000):04}"
    values = {"code": code, "sent_at": now, "expires_at": now + CODE_LIFETIME}
    # Wrong attempts are kept: a new code must not give new guesses.
    await db.execute(
        insert(SmsCode)
        .values(phone=phone, failed_attempts=0, **values)
        .on_conflict_do_update(index_elements=[SmsCode.phone], set_=values)
    )
    await db.commit()
    await sms.send_code(phone, code)


@router.post("/auth/sms/verify")
async def verify_sms_code(body: SmsVerify, db: Db) -> SignedInOut:
    phone, now = _valid_phone(body.phone), utcnow()
    row = await db.scalar(select(SmsCode).where(SmsCode.phone == phone).with_for_update())
    if row and row.locked_until and row.locked_until > now:
        raise HTTPException(429, "Слишком много неверных кодов. Попробуйте через 5 минут.")
    if row is None or row.code is None or row.expires_at < now:
        raise HTTPException(400, "Код устарел. Запросите новый.")
    if not secrets.compare_digest(row.code.encode(), body.code.strip().encode()):
        row.failed_attempts += 1
        if row.failed_attempts >= MAX_WRONG_CODES:
            row.failed_attempts, row.code = 0, None
            row.locked_until = now + LOCK_TIME
        await db.commit()
        raise HTTPException(400, "Неверный код. Проверьте SMS и введите ещё раз.")

    row.code, row.failed_attempts, row.locked_until = None, 0, None
    driver = await db.scalar(select(Driver).where(Driver.phone == phone))
    if driver is None:
        driver = Driver(phone=phone, consent_at=now, created_at=now)
        db.add(driver)
        await db.flush()
    token = new_token()
    db.add(DriverToken(token_hash=hash_token(token), driver_id=driver.id, created_at=now))
    out = SignedInOut(token=token, driver=await _driver_out(db, driver))
    await db.commit()
    return out


@router.post("/auth/sign-out", status_code=204)
async def sign_out(driver: CurrentDriver, token: BearerToken, db: Db) -> None:
    if await sessions.active_session(db, driver.id):
        raise HTTPException(409, "Сначала завершите стоянку.")
    await db.execute(delete(DriverToken).where(DriverToken.token_hash == hash_token(token)))
    await db.commit()


# Account


@router.get("/me")
async def get_me(driver: CurrentDriver, db: Db) -> DriverOut:
    return await _driver_out(db, driver)


@router.post("/me/vehicles")
async def add_vehicle(body: VehicleIn, driver: CurrentDriver, db: Db, hub: HubDep) -> DriverOut:
    """Sets the driver's plate. If the car is already inside, links its session."""
    plate = normalize_plate(body.plate)
    if plate is None:
        raise HTTPException(422, "Проверьте номер машины. Пример: 777ABA01.")
    if await sessions.active_session(db, driver.id):
        raise HTTPException(409, "Сначала завершите стоянку.")
    try:
        await db.execute(
            insert(Vehicle)
            .values(driver_id=driver.id, plate=plate)
            .on_conflict_do_update(index_elements=[Vehicle.driver_id], set_={"plate": plate})
        )
    except IntegrityError:
        raise HTTPException(409, "Этот номер уже добавил другой водитель.") from None
    await db.execute(
        update(ParkingSession)
        .where(
            ParkingSession.plate == plate,
            ParkingSession.driver_id.is_(None),
            ParkingSession.state.in_(ACTIVE_STATES),
        )
        .values(driver_id=driver.id)
    )
    out = await _driver_out(db, driver)
    await db.commit()
    await sessions.publish_session(db, hub, driver.id, utcnow())
    return out


# Sessions


@router.get("/me/sessions/current")
async def get_current_session(driver: CurrentDriver, db: Db) -> SessionOut | None:
    session = await sessions.current_session(db, driver.id)
    return SessionOut.of(session) if session else None


@router.get("/me/sessions")
async def get_history(driver: CurrentDriver, db: Db) -> list[SessionOut]:
    """Finished sessions, newest first (FR-26)."""
    rows = await db.scalars(
        select(ParkingSession)
        .where(
            ParkingSession.driver_id == driver.id,
            ParkingSession.state.in_([SessionState.PAID, SessionState.CLOSED]),
        )
        .order_by(ParkingSession.id.desc())
        .limit(100)
    )
    return [SessionOut.of(row) for row in rows]


@router.post("/sessions/check-in")
async def check_in(body: CheckInIn, driver: CurrentDriver, db: Db, hub: HubDep) -> SessionOut:
    if await db.get(Parking, body.parking_id) is None:
        raise HTTPException(404, "Парковка не найдена.")
    parking = await lock_parking(db, body.parking_id)
    if parking.entry_mode != EntryMode.APP:
        raise HTTPException(409, "Здесь въезд отмечает камера.")
    plate = await db.scalar(select(Vehicle.plate).where(Vehicle.driver_id == driver.id))
    if plate is None:
        raise HTTPException(409, "Добавьте номер машины.")
    now = utcnow()
    # A repeated tap returns the session that is already open.
    session = await sessions.active_session(db, driver.id) or await sessions.open_session(
        db, parking, plate=plate, driver_id=driver.id, method=EntryMode.APP, at=now
    )
    out = SessionOut.of(session)
    await db.commit()
    await sessions.publish_session(db, hub, driver.id, now)
    return out


@router.post("/sessions/{session_id}/check-out")
async def check_out(session_id: int, driver: CurrentDriver, db: Db, hub: HubDep) -> SessionOut:
    session = await db.scalar(
        select(ParkingSession)
        .where(ParkingSession.id == session_id, ParkingSession.driver_id == driver.id)
        .with_for_update(of=ParkingSession)
    )
    if session is None:
        raise HTTPException(404, "Сессия не найдена.")
    if session.entry_method != EntryMode.APP:
        raise HTTPException(409, "Здесь выезд отмечает камера.")
    now = utcnow()
    if session.state == SessionState.OPEN:
        sessions.record_exit(session, now)
    out = SessionOut.of(session)
    await db.commit()
    await sessions.publish_session(db, hub, driver.id, now)
    return out


class _LiveAuth(BaseModel):
    token: str


@router.websocket("/me/live")
async def live_session(socket: WebSocket) -> None:
    """The driver's session. The first message must be {"token": "..."}: browsers
    cannot set headers here, and tokens in the address end up in server logs."""
    await socket.accept()
    app = socket.app
    try:
        async with asyncio.timeout(10):
            auth = _LiveAuth.model_validate_json(await socket.receive_text())
    except WebSocketDisconnect:
        return
    except (ValidationError, TimeoutError, KeyError):
        await socket.close(code=4401)
        return
    async with app.state.sessionmaker() as db:
        driver = await find_driver(db, auth.token)
        if driver is None:
            await socket.close(code=4401)
            return
        topic = ("driver", driver.id)
        # Subscribe before reading, so that no change is lost in between.
        subscriber = app.state.hub.subscribe(topic)
        try:
            # End the transaction: the read below must see the newest data.
            await db.commit()
            message = await sessions.session_message(db, topic[1], utcnow())
        except BaseException:
            app.state.hub.unsubscribe(topic, subscriber)
            raise
    try:
        await socket.send_text(message.model_dump_json())
        await stream(socket, subscriber)
    except WebSocketDisconnect:
        pass
    finally:
        app.state.hub.unsubscribe(topic, subscriber)
