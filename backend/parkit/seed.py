"""Creates the pilot parking: python -m parkit.seed [--entry-mode plate|app]

Safe to run again: existing data stays, only the entry mode and the device
token are updated."""

import argparse
from datetime import UTC, datetime

from sqlalchemy import create_engine
from sqlalchemy.orm import Session

from .add_operator import save_operator
from .config import Settings
from .deps import hash_token
from .models import Closure, Device, EntryMode, Parking, Space, Tariff

PARKING_ID = 1
DEVICE_ID = "edge-01"


def seed(db: Session, device_token: str, entry_mode: EntryMode | None = None) -> None:
    parking = db.get(Parking, PARKING_ID)
    if parking is None:
        # The partner is not chosen yet: the place and the tariff are examples.
        parking = Parking(
            id=PARKING_ID,
            name="Пилотная парковка",
            lat=51.1283,
            lon=71.4305,
            entry_mode=EntryMode.PLATE,
        )
        db.add(parking)
        db.flush()
        db.add(
            Tariff(
                parking_id=PARKING_ID,
                price_per_hour=500,
                rounding_grace_min=15,
                valid_from=datetime(2020, 1, 1, tzinfo=UTC),
            )
        )
        # The same layout as in the app's mock: rows A and B of 10 spaces.
        for row, first_id, y in (("A", 1, 0), ("B", 11, 122)):
            for i in range(10):
                db.add(
                    Space(
                        id=first_id + i,
                        parking_id=PARKING_ID,
                        label=f"{row}{i + 1}",
                        map_x=1 + i * 34,
                        map_y=y,
                        distance_from_entrance_m=round(6 + i * 3.4),
                    )
                )
        db.flush()
        db.add(Closure(space_id=5, reason="Уборка снега", opened_at=datetime.now(UTC)))
    if entry_mode is not None:
        parking.entry_mode = entry_mode

    device = db.get(Device, DEVICE_ID)
    if device is None:
        device = Device(id=DEVICE_ID, parking_id=PARKING_ID)
        db.add(device)
    device.token_hash = hash_token(device_token)
    db.commit()


def main() -> None:
    parser = argparse.ArgumentParser(description="Create the pilot parking")
    parser.add_argument("--entry-mode", choices=[m.value for m in EntryMode])
    args = parser.parse_args()
    settings = Settings()
    with Session(create_engine(settings.database_url)) as db:
        seed(db, settings.device_token, args.entry_mode and EntryMode(args.entry_mode))
        if settings.demo_operator_password:
            save_operator(db, "operator", settings.demo_operator_password, PARKING_ID)
    print("Parking is ready.")


if __name__ == "__main__":
    main()
