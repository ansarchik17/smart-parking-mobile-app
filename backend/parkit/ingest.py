"""Data from the edge device (architecture, sections 6.4 and 13.1)."""

from datetime import timedelta

from fastapi import APIRouter, HTTPException
from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert

from . import sessions
from .deps import CurrentDevice, Db, HubDep, utcnow
from .models import GateEvent, Space, SpaceState
from .rules import SpaceStatus, StateSource, normalize_plate
from .schemas import IngestIn, IngestOut
from .status import compute_states, lock_parking, publish_states, save_changes

router = APIRouter(prefix="/api/v1", tags=["device"])

MAX_CLOCK_AHEAD = timedelta(seconds=2)


@router.post("/ingest")
async def ingest(body: IngestIn, device: CurrentDevice, db: Db, hub: HubDep) -> IngestOut:
    if body.device_id != device.id:
        raise HTTPException(403, "The token belongs to another device")
    now = utcnow()
    parking = await lock_parking(db, device.parking_id)

    space_ids = set(await db.scalars(select(Space.id).where(Space.parking_id == parking.id)))
    latest = now + MAX_CLOCK_AHEAD
    observations = [
        o for o in body.observations if o.observed_at <= latest and o.space_id in space_ids
    ]
    gate_events = [e for e in body.gate_events if e.occurred_at <= latest]

    states_by_space = {
        row.space_id: row
        for row in await db.scalars(select(SpaceState).where(SpaceState.space_id.in_(space_ids)))
    }
    for o in observations:
        row = states_by_space.get(o.space_id)
        if row is None:
            row = SpaceState(
                space_id=o.space_id, shown=SpaceStatus.UNKNOWN, source=StateSource.SYSTEM
            )
            db.add(row)
            states_by_space[o.space_id] = row
        # Data buffered during an outage can arrive after newer data.
        if row.observed_at is None or o.observed_at > row.observed_at:
            row.detected, row.detected_reason = o.state, o.reason
            row.confidence, row.observed_at = o.confidence, o.observed_at

    drivers_to_notify = set()
    for event in sorted(gate_events, key=lambda e: e.occurred_at):
        # A plate in a wrong format is a failed read, too.
        plate = normalize_plate(event.plate_text or "") if event.recognized else None
        inserted = await db.scalar(
            insert(GateEvent)
            .values(
                device_id=device.id,
                direction=event.direction,
                plate_text=plate or event.plate_text,
                confidence=event.confidence,
                recognized=plate is not None,
                occurred_at=event.occurred_at,
            )
            .on_conflict_do_nothing()
            .returning(GateEvent.id)
        )
        if inserted is None:
            continue  # Sent twice.
        handle = sessions.vehicle_entered if event.direction == "in" else sessions.vehicle_at_exit
        session = await handle(db, parking, plate, event.occurred_at)
        if session:
            drivers_to_notify.add(session.driver_id)

    device.last_seen_at = now
    device.clock_error = any(o.observed_at > latest for o in body.observations) or any(
        e.occurred_at > latest for e in body.gate_events
    )
    await db.flush()
    states = await compute_states(db, parking, now)
    await save_changes(db, states)
    await db.commit()

    # Sent even if no state changed: phones need the new time of the data.
    if observations:
        publish_states(hub, states)
    for driver_id in drivers_to_notify:
        await sessions.publish_session(db, hub, driver_id, now)
    accepted = len(observations) + len(gate_events)
    return IngestOut(
        accepted=accepted,
        rejected=len(body.observations) + len(body.gate_events) - accepted,
    )
