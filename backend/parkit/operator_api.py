"""Operator actions and lists (architecture, section 13.2). Every action that
changes data writes the audit log in the same transaction."""

import asyncio
from contextlib import suppress
from datetime import datetime, timedelta
from typing import Annotated, Any

from fastapi import APIRouter, HTTPException, Query, WebSocket, WebSocketDisconnect
from pydantic import AwareDatetime
from sqlalchemy import func, select, text, update
from sqlalchemy.ext.asyncio import AsyncSession

from . import sessions
from .deps import Db, HubDep, utcnow
from .models import (
    ACTIVE_STATES,
    AuditLog,
    BarrierEvent,
    Closure,
    Correction,
    Device,
    GateEvent,
    ParkingSession,
    Payment,
    PaymentStatus,
    SessionState,
    Space,
    SpaceState,
    Tariff,
    UserAccount,
    Vehicle,
)
from .operator_auth import (
    CurrentOperator,
    find_operator,
    has_access,
    lock_with_access,
    require_access,
)
from .realtime import Subscriber, receive_token, stream
from .rules import SpaceStatus, normalize_plate
from .schemas import (
    AuditOut,
    BarrierEventOut,
    ClosureIn,
    ClosureOut,
    CorrectionIn,
    CorrectionOut,
    OperatorSessionOut,
    OperatorSessionsMessage,
    QualityReportOut,
    ResolveIn,
    TariffIn,
    TariffOut,
)
from .status import refresh_states

router = APIRouter(prefix="/api/v1", tags=["operator"])

CORRECTION_LIFETIME = timedelta(minutes=15)
LIVE_CHECK_S = 15


def _audit(
    db: AsyncSession,
    user: UserAccount,
    parking_id: int,
    action: str,
    target: str,
    *,
    before: dict[str, Any] | None = None,
    after: dict[str, Any] | None = None,
    reason: str | None = None,
) -> None:
    db.add(
        AuditLog(
            user_id=user.id,
            parking_id=parking_id,
            action=action,
            target=target,
            before=before,
            after=after,
            reason=reason,
            created_at=utcnow(),
        )
    )


# Closures


def _closure_out(closure: Closure) -> ClosureOut:
    return ClosureOut(
        id=closure.id,
        space_id=closure.space_id,
        reason=closure.reason,
        opened_at=closure.opened_at,
    )


@router.get("/parkings/{parking_id}/closures")
async def get_closures(parking_id: int, user: CurrentOperator, db: Db) -> list[ClosureOut]:
    await require_access(db, user, parking_id)
    rows = await db.scalars(
        select(Closure)
        .join(Space)
        .where(Space.parking_id == parking_id, Closure.closed_at.is_(None))
        .order_by(Closure.space_id)
    )
    return [_closure_out(row) for row in rows]


@router.post("/closures", status_code=201)
async def close_spaces(
    body: ClosureIn, user: CurrentOperator, db: Db, hub: HubDep
) -> list[ClosureOut]:
    """Closes the given spaces or the whole parking. Spaces that are already closed are skipped."""
    parking = await lock_with_access(db, user, body.parking_id)
    spaces = (
        await db.scalars(select(Space).where(Space.parking_id == parking.id).order_by(Space.id))
    ).all()
    if body.space_ids is not None:
        wanted = set(body.space_ids)
        spaces = [space for space in spaces if space.id in wanted]
        if len(spaces) != len(wanted):
            raise HTTPException(404, "Место не найдено.")
    closed = set(
        await db.scalars(
            select(Closure.space_id).where(
                Closure.space_id.in_([space.id for space in spaces]), Closure.closed_at.is_(None)
            )
        )
    )
    spaces = [space for space in spaces if space.id not in closed]
    if not spaces:
        raise HTTPException(409, "Эти места уже закрыты.")

    now = utcnow()
    closures = [
        Closure(space_id=space.id, reason=body.reason, opened_by=user.id, opened_at=now)
        for space in spaces
    ]
    db.add_all(closures)
    for space in spaces:
        _audit(db, user, parking.id, "close_space", f"space {space.label}", reason=body.reason)
    await refresh_states(db, hub, parking, now)
    return [_closure_out(closure) for closure in closures]


@router.delete("/closures/{closure_id}", status_code=204)
async def remove_closure(closure_id: int, user: CurrentOperator, db: Db, hub: HubDep) -> None:
    space = await db.scalar(select(Space).join(Closure).where(Closure.id == closure_id))
    parking = await lock_with_access(db, user, space and space.parking_id)
    closure = await db.get(Closure, closure_id)
    if closure.closed_at is not None:
        raise HTTPException(409, "Место уже открыто.")
    now = utcnow()
    closure.closed_at, closure.closed_by = now, user.id
    _audit(
        db,
        user,
        parking.id,
        "open_space",
        f"space {space.label}",
        before={"closure_reason": closure.reason},
    )
    await refresh_states(db, hub, parking, now)


# Corrections


def _correction_out(correction: Correction) -> CorrectionOut:
    return CorrectionOut(
        id=correction.id,
        space_id=correction.space_id,
        detected_state=SpaceStatus(correction.detected_state),
        corrected_state=SpaceStatus(correction.corrected_state),
        reason=correction.reason,
        created_at=correction.created_at,
        expires_at=correction.expires_at,
    )


@router.get("/parkings/{parking_id}/corrections")
async def get_corrections(parking_id: int, user: CurrentOperator, db: Db) -> list[CorrectionOut]:
    """Corrections that are in force now."""
    await require_access(db, user, parking_id)
    rows = await db.scalars(
        select(Correction)
        .join(Space)
        .where(
            Space.parking_id == parking_id,
            Correction.removed_at.is_(None),
            Correction.expires_at > utcnow(),
        )
        .order_by(Correction.space_id)
    )
    return [_correction_out(row) for row in rows]


@router.post("/corrections", status_code=201)
async def correct_state(
    body: CorrectionIn, user: CurrentOperator, db: Db, hub: HubDep
) -> CorrectionOut:
    """Overrides the camera for 15 minutes. A new correction replaces the previous one."""
    space = await db.get(Space, body.space_id)
    parking = await lock_with_access(db, user, space and space.parking_id)
    now = utcnow()
    state = await db.get(SpaceState, space.id)
    fresh = (
        state is not None
        and state.observed_at is not None
        and now - state.observed_at <= timedelta(seconds=parking.freshness_limit_s)
    )
    detected = state.detected if fresh else SpaceStatus.UNKNOWN
    await db.execute(
        update(Correction)
        .where(Correction.space_id == space.id, Correction.removed_at.is_(None))
        .values(removed_at=now)
    )
    correction = Correction(
        space_id=space.id,
        detected_state=detected,
        corrected_state=body.state,
        reason=body.reason,
        created_by=user.id,
        created_at=now,
        expires_at=now + CORRECTION_LIFETIME,
    )
    db.add(correction)
    _audit(
        db,
        user,
        parking.id,
        "correct_state",
        f"space {space.label}",
        before={"detected": detected},
        after={"corrected": body.state},
        reason=body.reason,
    )
    await refresh_states(db, hub, parking, now)
    return _correction_out(correction)


@router.delete("/corrections/{correction_id}", status_code=204)
async def remove_correction(correction_id: int, user: CurrentOperator, db: Db, hub: HubDep) -> None:
    space = await db.scalar(select(Space).join(Correction).where(Correction.id == correction_id))
    parking = await lock_with_access(db, user, space and space.parking_id)
    correction = await db.get(Correction, correction_id)
    now = utcnow()
    if correction.removed_at is not None or correction.expires_at <= now:
        raise HTTPException(409, "Исправление уже не действует.")
    correction.removed_at = now
    _audit(
        db,
        user,
        parking.id,
        "remove_correction",
        f"space {space.label}",
        before={"corrected": correction.corrected_state},
    )
    await refresh_states(db, hub, parking, now)


# Sessions


@router.get("/parkings/{parking_id}/sessions")
async def get_sessions(
    parking_id: int,
    user: CurrentOperator,
    db: Db,
    state: Annotated[list[SessionState] | None, Query()] = None,
    problems: bool = False,
) -> list[OperatorSessionOut]:
    """Unfinished sessions, newest first. `state` picks other states, the last
    200 sessions at most; `problems` leaves only those that need the operator."""
    await require_access(db, user, parking_id)
    now = utcnow()
    if state:
        rows = await db.scalars(
            select(ParkingSession)
            .where(ParkingSession.parking_id == parking_id, ParkingSession.state.in_(state))
            .order_by(ParkingSession.id.desc())
            .limit(200)
        )
        result = [OperatorSessionOut.of(row, now) for row in rows]
    else:
        result = await sessions.unfinished_sessions(db, parking_id, now)
    return [s for s in result if s.problem] if problems else result


def _session_snapshot(session: ParkingSession) -> dict[str, Any]:
    return {"state": session.state, "plate": session.plate, "amount": session.amount}


@router.post("/sessions/{session_id}/resolve")
async def resolve_session(
    session_id: int, body: ResolveIn, user: CurrentOperator, db: Db, hub: HubDep
) -> OperatorSessionOut:
    """Returns the session that changed. If the plate was read only by the
    operator at the exit, this is the open session of that car."""
    parking_id = await db.scalar(
        select(ParkingSession.parking_id).where(ParkingSession.id == session_id)
    )
    parking = await lock_with_access(db, user, parking_id)
    session = await db.scalar(
        select(ParkingSession)
        .where(ParkingSession.id == session_id)
        .with_for_update(of=ParkingSession)
    )
    now = utcnow()
    before = _session_snapshot(session)
    changed = [session]

    if body.action == "enter_plate":
        changed = await _enter_plate(db, session, body.plate, now)
    elif session.state not in (*ACTIVE_STATES, SessionState.NEEDS_REVIEW):
        raise HTTPException(409, "Эта стоянка уже завершена.")
    elif body.action == "allow_exit":
        if session.state == SessionState.OPEN:
            raise HTTPException(409, "Машина ещё не у выезда. Стоянку можно закрыть.")
        await _cancel_payment(db, session, now)
        sessions.allow_exit(db, session, "operator", now, user.id)
    else:
        await _cancel_payment(db, session, now)
        session.state, session.closed_at = SessionState.CLOSED, now

    _audit(
        db,
        user,
        parking.id,
        body.action,
        f"session {session_id}",
        before=before,
        after={**_session_snapshot(changed[0]), "session_id": changed[0].id},
        reason=body.reason,
    )
    await db.commit()
    for item in changed:
        await sessions.publish_session(db, hub, item, now)
    return OperatorSessionOut.of(changed[0], now)


async def _enter_plate(
    db: AsyncSession, session: ParkingSession, plate_text: str, now: datetime
) -> list[ParkingSession]:
    if session.state != SessionState.NEEDS_REVIEW:
        raise HTTPException(409, "Номер можно ввести только для спорной стоянки.")
    plate = normalize_plate(plate_text)
    if plate is None:
        raise HTTPException(422, "Проверьте номер машины. Пример: 777ABA01.")
    active = await sessions.find_active(db, plate)

    if session.exit_at is None:  # Not read at the entry: the session continues.
        if active:
            raise HTTPException(409, "У этой машины уже есть открытая стоянка.")
        session.plate = plate
        session.driver_id = await db.scalar(select(Vehicle.driver_id).where(Vehicle.plate == plate))
        session.state = SessionState.OPEN
        return [session]

    # Not read at the exit: finish the session that was opened at the entry.
    if active is None or active.state != SessionState.OPEN or active.entry_at > session.exit_at:
        raise HTTPException(409, "Открытой стоянки с таким номером нет.")
    sessions.record_exit(db, active, session.exit_at)
    session.plate, session.state, session.closed_at = plate, SessionState.CLOSED, now
    return [active, session]


async def _cancel_payment(db: AsyncSession, session: ParkingSession, now: datetime) -> None:
    """Otherwise the driver could still pay for a session that is already settled."""
    await db.execute(
        update(Payment)
        .where(Payment.session_id == session.id, Payment.status == PaymentStatus.PENDING)
        .values(status=PaymentStatus.CANCELLED, confirmed_at=now)
    )


@router.get("/parkings/{parking_id}/barrier")
async def get_barrier_events(
    parking_id: int, user: CurrentOperator, db: Db
) -> list[BarrierEventOut]:
    """The last 20 times the simulated barrier opened."""
    await require_access(db, user, parking_id)
    rows = await db.execute(
        select(BarrierEvent, ParkingSession.plate)
        .join(ParkingSession, ParkingSession.id == BarrierEvent.session_id)
        .where(ParkingSession.parking_id == parking_id)
        .order_by(BarrierEvent.id.desc())
        .limit(20)
    )
    return [
        BarrierEventOut(
            session_id=event.session_id,
            plate=plate,
            reason=event.reason,
            created_at=event.created_at,
        )
        for event, plate in rows
    ]


# Tariff, log and report


@router.put("/parkings/{parking_id}/tariff")
async def set_tariff(parking_id: int, body: TariffIn, user: CurrentOperator, db: Db) -> TariffOut:
    """Applies only to sessions opened after the change (FR-40)."""
    parking = await lock_with_access(db, user, parking_id)
    now = utcnow()
    old = await sessions.current_tariff(db, parking.id, now)
    db.add(
        Tariff(
            parking_id=parking.id,
            price_per_hour=body.price_per_hour,
            rounding_grace_min=body.grace_minutes,
            valid_from=now,
        )
    )
    out = TariffOut(price_per_hour=body.price_per_hour, grace_minutes=body.grace_minutes)
    _audit(
        db,
        user,
        parking.id,
        "set_tariff",
        f"parking {parking.id}",
        before={"price_per_hour": old.price_per_hour, "grace_minutes": old.rounding_grace_min},
        after=out.model_dump(),
        reason=body.reason,
    )
    await db.commit()
    return out


@router.get("/audit")
async def get_audit(
    parking_id: int,
    user: CurrentOperator,
    db: Db,
    before_id: int | None = None,
    limit: Annotated[int, Query(ge=1, le=200)] = 50,
) -> list[AuditOut]:
    """Newest first. For the next page pass the last id as `before_id`."""
    await require_access(db, user, parking_id)
    query = (
        select(AuditLog, UserAccount.login)
        .join(UserAccount)
        .where(AuditLog.parking_id == parking_id)
        .order_by(AuditLog.id.desc())
        .limit(limit)
    )
    if before_id is not None:
        query = query.where(AuditLog.id < before_id)
    return [
        AuditOut(
            id=row.id,
            login=login,
            action=row.action,
            target=row.target,
            before=row.before,
            after=row.after,
            reason=row.reason,
            created_at=row.created_at,
        )
        for row, login in await db.execute(query)
    ]


_UNKNOWN_SHARE = text("""
    WITH periods AS (
        SELECT h.state,
               greatest(h.started_at, :start) AS begins,
               least(
                   coalesce(
                       lead(h.started_at) OVER (PARTITION BY h.space_id ORDER BY h.id), :finish
                   ),
                   :finish
               ) AS ends
        FROM state_history h JOIN space s ON s.id = h.space_id
        WHERE s.parking_id = :parking_id AND h.started_at < :finish
    )
    SELECT (sum(extract(epoch FROM ends - begins)) FILTER (WHERE state = 'unknown')
            / sum(extract(epoch FROM ends - begins)))::float,
           count(*)
    FROM periods WHERE ends > begins
""")


@router.get("/reports/quality")
async def get_quality_report(
    parking_id: int,
    from_: Annotated[AwareDatetime, Query(alias="from")],
    to: AwareDatetime,
    user: CurrentOperator,
    db: Db,
) -> QualityReportOut:
    """Data quality for a period (FR-39). Time in the future is not counted."""
    await require_access(db, user, parking_id)
    if from_ >= to:
        raise HTTPException(422, "Начало периода должно быть раньше конца.")
    share, periods = (
        await db.execute(
            _UNKNOWN_SHARE,
            {"start": from_, "finish": min(to, utcnow()), "parking_id": parking_id},
        )
    ).one()
    corrections = await db.scalar(
        select(func.count())
        .select_from(Correction)
        .join(Space)
        .where(
            Space.parking_id == parking_id,
            Correction.created_at >= from_,
            Correction.created_at < to,
        )
    )
    reads, failed = (
        await db.execute(
            select(func.count(), func.count().filter(GateEvent.recognized.is_(False)))
            .select_from(GateEvent)
            .join(Device)
            .where(
                Device.parking_id == parking_id,
                GateEvent.occurred_at >= from_,
                GateEvent.occurred_at < to,
            )
        )
    ).one()
    return QualityReportOut(
        from_=from_,
        to=to,
        unknown_share=round(share or 0, 4) if periods else None,
        corrections=corrections,
        gate_reads=reads,
        failed_gate_reads=failed,
    )


# Live channel


@router.websocket("/parkings/{parking_id}/operator-live")
async def live_operator(socket: WebSocket, parking_id: int) -> None:
    """Unfinished sessions and the barrier. The first message must be
    {"token": "..."}. Closes with 4401 when the operator's session ends."""
    await socket.accept()
    app = socket.app
    token = await receive_token(socket)
    if token is None:
        return
    topic = ("operators", parking_id)
    # Subscribe before reading, so that no change is lost in between.
    subscriber = app.state.hub.subscribe(topic)
    watcher = None
    try:
        now = utcnow()
        async with app.state.sessionmaker() as db:
            user = await find_operator(db, token, now)
            if user is None or not await has_access(db, user, parking_id):
                await socket.close(code=4401 if user is None else 4403)
                return
            message = OperatorSessionsMessage(
                server_time=now, sessions=await sessions.unfinished_sessions(db, parking_id, now)
            )
        await socket.send_text(message.model_dump_json())
        watcher = asyncio.create_task(_close_when_expired(app, token, subscriber))
        await stream(socket, subscriber)
    except WebSocketDisconnect:
        pass
    finally:
        app.state.hub.unsubscribe(topic, subscriber)
        if watcher:
            watcher.cancel()
            with suppress(asyncio.CancelledError):
                await watcher


async def _close_when_expired(app: Any, token: str, subscriber: Subscriber) -> None:
    while True:
        await asyncio.sleep(LIVE_CHECK_S)
        async with app.state.sessionmaker() as db:
            if await find_operator(db, token, utcnow()) is None:
                subscriber.close(4401)
                return
