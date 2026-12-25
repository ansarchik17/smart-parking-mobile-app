"""Map and schematic. No sign-in needed (FR-18)."""

from fastapi import APIRouter, HTTPException, WebSocket, WebSocketDisconnect
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from .deps import Db, utcnow
from .models import EntryMode, Parking, Space
from .realtime import stream
from .schemas import ParkingOut, SpaceOut, StatesOut, TariffOut
from .sessions import current_tariff
from .status import compute_states

router = APIRouter(prefix="/api/v1/parkings", tags=["public"])


async def _get_parking(db: AsyncSession, parking_id: int) -> Parking:
    parking = await db.get(Parking, parking_id)
    if parking is None:
        raise HTTPException(404, "Парковка не найдена.")
    return parking


@router.get("")
async def get_parkings(db: Db) -> list[ParkingOut]:
    now = utcnow()
    result = []
    for parking in (await db.scalars(select(Parking).order_by(Parking.id))).all():
        states = await compute_states(db, parking, now)
        tariff = await current_tariff(db, parking.id, now)
        result.append(
            ParkingOut(
                id=parking.id,
                name=parking.name,
                lat=parking.lat,
                lon=parking.lon,
                entry_mode=EntryMode(parking.entry_mode),
                freshness_limit_s=parking.freshness_limit_s,
                tariff=TariffOut(
                    price_per_hour=tariff.price_per_hour,
                    grace_minutes=tariff.rounding_grace_min,
                ),
                free=states.free,
                occupied=states.occupied,
                updated_at=states.updated_at,
            )
        )
    return result


@router.get("/{parking_id}/layout")
async def get_layout(parking_id: int, db: Db) -> list[SpaceOut]:
    await _get_parking(db, parking_id)
    spaces = await db.scalars(
        select(Space).where(Space.parking_id == parking_id).order_by(Space.id)
    )
    return [
        SpaceOut(
            id=space.id,
            label=space.label,
            x=space.map_x,
            y=space.map_y,
            distance_from_entrance_m=space.distance_from_entrance_m,
        )
        for space in spaces
    ]


@router.get("/{parking_id}/states")
async def get_states(parking_id: int, db: Db) -> StatesOut:
    return await compute_states(db, await _get_parking(db, parking_id), utcnow())


@router.websocket("/{parking_id}/live")
async def live_states(socket: WebSocket, parking_id: int) -> None:
    """Sends all states on connect, on every camera update and on every change."""
    app = socket.app
    topic = ("parking", parking_id)
    subscriber = app.state.hub.subscribe(topic)
    try:
        async with app.state.sessionmaker() as db:
            parking = await db.get(Parking, parking_id)
            states = await compute_states(db, parking, utcnow()) if parking else None
        await socket.accept()
        if states is None:
            await socket.close(code=4404)
            return
        await socket.send_text(states.model_dump_json())
        await stream(socket, subscriber)
    except WebSocketDisconnect:
        pass
    finally:
        app.state.hub.unsubscribe(topic, subscriber)
