"""Status engine: computes what the apps show and tells them about it."""

from datetime import datetime, timedelta

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from .models import Closure, Correction, Parking, Space, SpaceState, StateHistory
from .realtime import Hub
from .rules import SpaceStatus, displayed_state, summarize
from .schemas import SpaceStateOut, StatesOut


async def lock_parking(db: AsyncSession, parking_id: int) -> Parking:
    """Changes of one parking run one after another: observations and the sweeper."""
    return (
        await db.scalars(
            select(Parking).where(Parking.id == parking_id).with_for_update(key_share=True)
        )
    ).one()


async def compute_states(db: AsyncSession, parking: Parking, now: datetime) -> StatesOut:
    limit = timedelta(seconds=parking.freshness_limit_s)
    rows = (
        await db.execute(
            select(Space.id, SpaceState)
            .outerjoin(SpaceState, SpaceState.space_id == Space.id)
            .where(Space.parking_id == parking.id)
            .order_by(Space.id)
        )
    ).all()
    closures = {
        closure.space_id: closure
        for closure in await db.scalars(
            select(Closure)
            .join(Space, Space.id == Closure.space_id)
            .where(Space.parking_id == parking.id, Closure.closed_at.is_(None))
            .order_by(Closure.id)
        )
    }

    corrections = {
        correction.space_id: correction
        for correction in await db.scalars(
            select(Correction)
            .join(Space, Space.id == Correction.space_id)
            .where(
                Space.parking_id == parking.id,
                Correction.removed_at.is_(None),
                Correction.expires_at > now,
            )
            .order_by(Correction.id)
        )
    }

    spaces = []
    for space_id, state in rows:
        closure, correction = closures.get(space_id), corrections.get(space_id)
        if closure:
            state_time = closure.opened_at
        elif correction:
            state_time = correction.created_at
        else:
            state_time = state.observed_at if state else None
        shown = displayed_state(
            closure_reason=closure.reason if closure else None,
            corrected=SpaceStatus(correction.corrected_state) if correction else None,
            detected=SpaceStatus(state.detected) if state and state.detected else None,
            detected_reason=state.detected_reason if state else None,
            observed_at=state.observed_at if state else None,
            now=now,
            limit=limit,
        )
        spaces.append(
            SpaceStateOut(
                space_id=space_id,
                state=shown.status,
                source=shown.source,
                reason=shown.reason,
                state_time=state_time,
            )
        )

    updated_at = max(
        (state.observed_at for _, state in rows if state and state.observed_at), default=None
    )
    summary = summarize((s.state for s in spaces), updated_at, now, limit)
    return StatesOut(
        parking_id=parking.id,
        server_time=now,
        updated_at=updated_at,
        free=summary.free,
        occupied=summary.occupied,
        spaces=spaces,
    )


async def save_changes(db: AsyncSession, states: StatesOut) -> bool:
    """Writes history for spaces whose shown state changed. The parking must be locked."""
    saved = {
        row.space_id: row
        for row in await db.scalars(
            select(SpaceState).where(SpaceState.space_id.in_([s.space_id for s in states.spaces]))
        )
    }
    changed = False
    for space in states.spaces:
        row = saved.get(space.space_id)
        if row and (row.shown, row.source, row.reason) == (space.state, space.source, space.reason):
            continue
        if row is None:
            row = SpaceState(space_id=space.space_id)
            db.add(row)
        row.shown, row.source, row.reason = space.state, space.source, space.reason
        db.add(
            StateHistory(
                space_id=space.space_id,
                state=space.state,
                source=space.source,
                reason=space.reason,
                started_at=states.server_time,
            )
        )
        changed = True
    return changed


def publish_states(hub: Hub, states: StatesOut) -> None:
    hub.publish(("parking", states.parking_id), states)


async def refresh_states(db: AsyncSession, hub: Hub, parking: Parking, now: datetime) -> None:
    """Commits an operator's change and shows it to drivers. The parking must be locked."""
    await db.flush()
    states = await compute_states(db, parking, now)
    await save_changes(db, states)
    await db.commit()
    publish_states(hub, states)


async def sweep(db: AsyncSession, hub: Hub, now: datetime) -> None:
    """Runs every second and turns old data into Unknown (FR-03, FR-08)."""
    parking_ids = (await db.scalars(select(Parking.id))).all()
    await db.commit()
    for parking_id in parking_ids:
        parking = await lock_parking(db, parking_id)
        states = await compute_states(db, parking, now)
        changed = await save_changes(db, states)
        await db.commit()
        if changed:
            publish_states(hub, states)
