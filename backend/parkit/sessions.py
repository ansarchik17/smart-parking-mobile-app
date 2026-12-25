"""Parking session state machine (architecture, section 7)."""

from datetime import datetime, timedelta
from typing import Literal

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from .models import (
    ACTIVE_STATES,
    BarrierEvent,
    EntryMode,
    Parking,
    ParkingSession,
    SessionState,
    Tariff,
    Vehicle,
)
from .realtime import Hub
from .rules import amount_for, duration_minutes
from .schemas import (
    BarrierMessage,
    OperatorSessionOut,
    OperatorSessionsMessage,
    SessionMessage,
    SessionOut,
)

# The exit camera can read the same car again while it is leaving.
REPEATED_READ_WINDOW = timedelta(minutes=5)


async def current_tariff(db: AsyncSession, parking_id: int, at: datetime) -> Tariff:
    return (
        await db.scalars(
            select(Tariff)
            .where(Tariff.parking_id == parking_id, Tariff.valid_from <= at)
            .order_by(Tariff.valid_from.desc(), Tariff.id.desc())
            .limit(1)
        )
    ).one()


async def current_session(db: AsyncSession, driver_id: int) -> ParkingSession | None:
    """The newest session, until the car has left."""
    session = await db.scalar(
        select(ParkingSession)
        .where(ParkingSession.driver_id == driver_id)
        .order_by(ParkingSession.id.desc())
        .limit(1)
    )
    return None if session is None or session.state == SessionState.CLOSED else session


async def active_session(db: AsyncSession, driver_id: int) -> ParkingSession | None:
    return await db.scalar(
        select(ParkingSession).where(
            ParkingSession.driver_id == driver_id, ParkingSession.state.in_(ACTIVE_STATES)
        )
    )


async def open_session(
    db: AsyncSession,
    parking: Parking,
    *,
    plate: str,
    driver_id: int | None,
    method: EntryMode,
    at: datetime,
) -> ParkingSession:
    session = ParkingSession(
        parking_id=parking.id,
        driver_id=driver_id,
        plate=plate,
        entry_method=method,
        entry_at=at,
        tariff=await current_tariff(db, parking.id, at),
        state=SessionState.OPEN,
    )
    db.add(session)
    await db.flush()
    return session


def allow_exit(
    db: AsyncSession,
    session: ParkingSession,
    reason: Literal["paid", "operator"],
    now: datetime,
    user_id: int | None = None,
) -> None:
    """The only way to open the barrier. A real barrier would get its command here."""
    session.state = SessionState.PAID
    db.add(BarrierEvent(session_id=session.id, reason=reason, user_id=user_id, created_at=now))


def record_exit(db: AsyncSession, session: ParkingSession, at: datetime) -> None:
    """The amount is calculated once, here. A free stay needs no payment."""
    session.exit_at = at
    session.duration_min = duration_minutes(session.entry_at, at)
    session.amount = amount_for(
        session.duration_min, session.tariff.price_per_hour, session.tariff.rounding_grace_min
    )
    if session.amount:
        session.state = SessionState.AWAITING_PAYMENT
    else:
        allow_exit(db, session, "paid", at)


async def vehicle_entered(
    db: AsyncSession, parking: Parking, plate: str | None, at: datetime
) -> ParkingSession | None:
    """Returns the new session, or None if the car is already inside."""
    if plate is None:
        return await _needs_review(db, parking, plate=None, entry_at=at)
    if await find_active(db, plate):
        return None
    driver_id = await db.scalar(select(Vehicle.driver_id).where(Vehicle.plate == plate))
    return await open_session(
        db, parking, plate=plate, driver_id=driver_id, method=EntryMode.PLATE, at=at
    )


async def vehicle_at_exit(
    db: AsyncSession, parking: Parking, plate: str | None, at: datetime
) -> ParkingSession | None:
    """Returns the changed session, or None if nothing changed."""
    if plate is None:
        return await _needs_review(db, parking, plate=None, exit_at=at)
    active = await find_active(db, plate)
    if active and active.state != SessionState.OPEN:
        return None  # Still at the barrier, not paid yet.
    if active and active.entry_at <= at:
        record_exit(db, active, at)
        return active

    last = await db.scalar(
        select(ParkingSession)
        .where(ParkingSession.plate == plate, ParkingSession.parking_id == parking.id)
        .order_by(ParkingSession.id.desc())
        .limit(1)
        .with_for_update(of=ParkingSession)
    )
    if last and last.state == SessionState.PAID:
        last.state = SessionState.CLOSED
        last.closed_at = at
        return last
    if last and last.state in (SessionState.CLOSED, SessionState.NEEDS_REVIEW):
        handled_at = last.closed_at or last.exit_at
        if handled_at and abs(at - handled_at) <= REPEATED_READ_WINDOW:
            return None
    return await _needs_review(db, parking, plate=plate, exit_at=at)


async def find_active(db: AsyncSession, plate: str) -> ParkingSession | None:
    return await db.scalar(
        select(ParkingSession)
        .where(ParkingSession.plate == plate, ParkingSession.state.in_(ACTIVE_STATES))
        .with_for_update(of=ParkingSession)
    )


async def _needs_review(
    db: AsyncSession,
    parking: Parking,
    *,
    plate: str | None,
    entry_at: datetime | None = None,
    exit_at: datetime | None = None,
) -> ParkingSession:
    """A case for the operator (FR-29). It is not linked to a driver."""
    session = ParkingSession(
        parking_id=parking.id,
        plate=plate,
        entry_method=EntryMode.PLATE,
        entry_at=entry_at,
        exit_at=exit_at,
        tariff=await current_tariff(db, parking.id, entry_at or exit_at),
        state=SessionState.NEEDS_REVIEW,
    )
    db.add(session)
    await db.flush()
    return session


async def session_message(db: AsyncSession, driver_id: int, now: datetime) -> SessionMessage:
    session = await current_session(db, driver_id)
    return SessionMessage(server_time=now, session=SessionOut.of(session) if session else None)


async def publish_to_driver(
    db: AsyncSession, hub: Hub, driver_id: int | None, now: datetime
) -> None:
    if driver_id is not None:
        hub.publish(("driver", driver_id), await session_message(db, driver_id, now))


async def unfinished_sessions(
    db: AsyncSession, parking_id: int, now: datetime
) -> list[OperatorSessionOut]:
    rows = await db.scalars(
        select(ParkingSession)
        .where(
            ParkingSession.parking_id == parking_id,
            ParkingSession.state.in_([*ACTIVE_STATES, SessionState.NEEDS_REVIEW]),
        )
        .order_by(ParkingSession.id.desc())
    )
    return [OperatorSessionOut.of(row, now) for row in rows]


async def publish_session(
    db: AsyncSession, hub: Hub, session: ParkingSession, now: datetime
) -> None:
    """Tells the driver and the operators about a changed session. Call it after
    commit, so that nobody sees a change that was rolled back."""
    await publish_to_driver(db, hub, session.driver_id, now)
    topic = ("operators", session.parking_id)
    if hub.has_subscribers(topic):
        hub.publish(
            topic,
            OperatorSessionsMessage(
                server_time=now, sessions=await unfinished_sessions(db, session.parking_id, now)
            ),
        )
        # A session becomes Paid once, and that is when the barrier opens.
        if session.state == SessionState.PAID:
            hub.publish(topic, BarrierMessage(session_id=session.id, plate=session.plate))
