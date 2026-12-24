"""JSON bodies of the API."""

from typing import Literal

from pydantic import AwareDatetime, BaseModel, Field

from .models import EntryMode, ParkingSession, SessionState
from .rules import SpaceStatus, StateSource


class TariffOut(BaseModel):
    price_per_hour: int
    grace_minutes: int


class ParkingOut(BaseModel):
    id: int
    name: str
    lat: float
    lon: float
    entry_mode: EntryMode
    freshness_limit_s: int
    tariff: TariffOut
    # Both are null when the data is older than the freshness limit.
    free: int | None
    occupied: int | None
    updated_at: AwareDatetime | None


class SpaceOut(BaseModel):
    id: int
    label: str
    x: float
    y: float
    distance_from_entrance_m: int


class SpaceStateOut(BaseModel):
    space_id: int
    state: SpaceStatus
    source: StateSource
    reason: str | None
    state_time: AwareDatetime | None


class StatesOut(BaseModel):
    """Everything the schematic needs. `GET .../states` and the live channel use the same body."""

    type: Literal["states"] = "states"
    parking_id: int
    server_time: AwareDatetime
    updated_at: AwareDatetime | None
    free: int | None
    occupied: int | None
    spaces: list[SpaceStateOut]


class SessionOut(BaseModel):
    session_id: int
    state: SessionState
    plate: str | None
    entry_mode: EntryMode
    entry_at: AwareDatetime | None
    exit_at: AwareDatetime | None
    duration_min: int | None
    amount: int | None
    tariff: TariffOut

    @classmethod
    def of(cls, session: ParkingSession) -> "SessionOut":
        return cls(
            session_id=session.id,
            state=SessionState(session.state),
            plate=session.plate,
            entry_mode=EntryMode(session.entry_method),
            entry_at=session.entry_at,
            exit_at=session.exit_at,
            duration_min=session.duration_min,
            amount=session.amount,
            tariff=TariffOut(
                price_per_hour=session.tariff.price_per_hour,
                grace_minutes=session.tariff.rounding_grace_min,
            ),
        )


class SessionMessage(BaseModel):
    """Live channel of a driver. `session` is null when there is none to show."""

    type: Literal["session"] = "session"
    server_time: AwareDatetime
    session: SessionOut | None


class SmsRequest(BaseModel):
    phone: str


class SmsVerify(BaseModel):
    phone: str
    code: str = Field(max_length=10)
    # A driver cannot sign in without agreeing to data processing (NFR-05).
    consent: Literal[True]


class DriverOut(BaseModel):
    phone: str
    plate: str | None


class SignedInOut(BaseModel):
    token: str
    driver: DriverOut


class VehicleIn(BaseModel):
    plate: str


class CheckInIn(BaseModel):
    parking_id: int


class PaymentOut(BaseModel):
    id: int
    session_id: int
    amount: int
    payment_url: str


class ObservationIn(BaseModel):
    space_id: int
    observed_at: AwareDatetime
    state: Literal["free", "occupied", "unknown"]
    confidence: float | None = Field(default=None, ge=0, le=1)
    reason: Literal["low_confidence", "view_lost"] | None = None


class GateEventIn(BaseModel):
    direction: Literal["in", "out"]
    plate_text: str | None = Field(default=None, max_length=20)
    confidence: float | None = Field(default=None, ge=0, le=1)
    recognized: bool
    occurred_at: AwareDatetime


class IngestIn(BaseModel):
    device_id: str
    observations: list[ObservationIn] = Field(default=[], max_length=1000)
    gate_events: list[GateEventIn] = Field(default=[], max_length=1000)


class IngestOut(BaseModel):
    """Rejected items must not be sent again: they would be rejected every time."""

    accepted: int
    rejected: int


class WebhookIn(BaseModel):
    payment_id: str
    status: Literal["succeeded", "declined"]
